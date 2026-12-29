import Foundation

public enum CompletionShell: String, Sendable, CaseIterable {
    case zsh
    case bash
    case fish
}

/// シェルの補完スクリプトを作る．オプションの一覧と説明は，ヘルプの文章から読み取る．
public enum CLICompletions {
    struct Option: Equatable {
        /// `-r` や `--replace`．
        var names: [String]
        /// `<name>` や `[path]`．値を取らなければ nil．
        var argument: String?
        var summary: String

        var takesValue: Bool { argument != nil }
        /// `[path]` のように，値を省ける．
        var isValueOptional: Bool { argument?.hasPrefix("[") == true }
        var candidates: Candidates { names.compactMap { CLICompletions.candidates[$0] }.first ?? .none }
    }

    /// 値の候補．
    enum Candidates: Equatable {
        case none
        case words([String])
        case templates
        case files
    }

    /// 補完を使えるコマンドの名前．
    private static let commands = ["quick-memo", "memo", "m"]
    private static let commandWords = [CLIParser.doctorCommand, CLIParser.configCommand]
    private static let candidates: [String: Candidates] = [
        "--color": .words(MemoColorTag.allCases.map(\.rawValue)),
        "--page": .words((1...MemoSession.maxPages).map(String.init)),
        "--agent": .words(AgentActivity.State.allCases.map(\.rawValue)),
        "--tab": .words([CLIParser.activeTabName]),
        "--completions": .words(CompletionShell.allCases.map(\.rawValue)),
        "--template": .templates,
        "--delete-template": .templates,
        "--export": .files,
    ]

    public static func script(for shell: CompletionShell) -> String {
        let options = options(in: CLIParser.helpText())
        switch shell {
        case .zsh: return zsh(options)
        case .bash: return bash(options)
        case .fish: return fish(options)
        }
    }

    /// 「-r, --replace   説明」のように並んだ行を読み取る．
    static func options(in help: String) -> [Option] {
        help.components(separatedBy: "\n").compactMap { line in
            let line = line.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("-"), let gap = line.range(of: "  ") else { return nil }
            let words = line[..<gap.lowerBound].split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
            return Option(
                names: words.filter { $0.hasPrefix("-") },
                argument: words.first { !$0.hasPrefix("-") },
                summary: line[gap.upperBound...].trimmingCharacters(in: .whitespaces)
            )
        }
    }

    // MARK: - zsh

    private static func zsh(_ options: [Option]) -> String {
        let specs = options.flatMap { option -> [String] in
            let exclusions = option.names.count > 1 ? "(\(option.names.joined(separator: " ")))" : ""
            let summary = option.summary
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "[", with: "\\[")
                .replacingOccurrences(of: "]", with: "\\]")
            return option.names.map { "    " + quoted("\(exclusions)\($0)[\(summary)]\(zshValue(option))") + " \\" }
        }
        // メモに書く文章は「( )」にして，候補も案内も出さない．案内を出すと，オプションを補えなくなる．
        return """
        #compdef \(commands.joined(separator: " "))

        _quick_memo_templates() {
          local -a names
          names=(${(f)"$(quick-memo --templates 2>/dev/null)"})
          compadd -a names
        }

        _quick_memo() {
          _arguments -S \\
        \(specs.joined(separator: "\n"))
            '1::command:(\(commandWords.joined(separator: " ")))' \\
            '*:text:( )'
        }

        if [[ "${funcstack[1]}" == "_quick_memo" ]]; then
          _quick_memo "$@"
        else
          compdef _quick_memo \(commands.joined(separator: " "))
        fi

        """
    }

    private static func zshValue(_ option: Option) -> String {
        guard let argument = option.argument else { return "" }
        let name = argument.trimmingCharacters(in: CharacterSet(charactersIn: "<>[]"))
        let action: String
        switch option.candidates {
        case .none: action = ""
        case .words(let words): action = "(\(words.joined(separator: " ")))"
        case .templates: action = "_quick_memo_templates"
        case .files: action = "_files"
        }
        return "\(option.isValueOptional ? "::" : ":")\(name):\(action.isEmpty ? " " : action)"
    }

    // MARK: - bash

    /// macOS 標準の bash 3.2 でも動く書き方だけを使う．
    private static func bash(_ options: [Option]) -> String {
        let cases = options.filter(\.takesValue).map { option in
            let action: String
            switch option.candidates {
            case .none: action = ""
            case .words(let words): action = "COMPREPLY=($(compgen -W \(quoted(words.joined(separator: " "))) -- \"$current\"))"
            // 名前に含まれる記号が実行されないよう，compgen には渡さない．
            case .templates:
                action = """
                while IFS= read -r name; do
                        [[ "$name" == "$current"* ]] && COMPREPLY+=("$(printf '%q' "$name")")
                      done < <(quick-memo --templates 2>/dev/null)
                """
            case .files:
                action = """
                compopt -o filenames 2>/dev/null
                      while IFS= read -r name; do COMPREPLY+=("$name"); done < <(compgen -f -- "$current")
                """
            }
            // 省ける値の後では，続けてほかのオプションも選べるようにする．
            let body = option.isValueOptional ? "if [[ \"$current\" != -* ]]; then\n      \(action.isEmpty ? ":" : action)\n      return\n      fi"
                : "\(action.isEmpty ? ":" : action)\n      return"
            return "    \(option.names.joined(separator: "|")))\n      \(body)\n      ;;"
        }
        let names = options.flatMap(\.names).filter { $0 != "-" }
        return """
        _quick_memo() {
          local current="${COMP_WORDS[COMP_CWORD]}" previous="${COMP_WORDS[COMP_CWORD-1]}" name
          COMPREPLY=()
          case "$previous" in
        \(cases.joined(separator: "\n"))
          esac
          if [[ "$current" == -* ]]; then
            COMPREPLY=($(compgen -W \(quoted(names.joined(separator: " "))) -- "$current"))
          elif [[ "$COMP_CWORD" -eq 1 ]]; then
            COMPREPLY=($(compgen -W \(quoted(commandWords.joined(separator: " "))) -- "$current"))
          fi
        }
        complete -F _quick_memo \(commands.joined(separator: " "))

        """
    }

    // MARK: - fish

    private static func fish(_ options: [Option]) -> String {
        let lines = options.map { option -> String in
            var words = ["complete -c $command"]
            for name in option.names where name != "-" {
                words.append(name.hasPrefix("--") ? "-l \(name.dropFirst(2))" : "-s \(name.dropFirst())")
            }
            if option.takesValue, !option.isValueOptional { words.append("-r") }
            switch option.candidates {
            case .none: break
            case .words(let list): words.append("-a \(fishQuoted(list.joined(separator: " ")))")
            case .templates: words.append("-a \(fishQuoted("(quick-memo --templates 2>/dev/null)"))")
            case .files: words.append("-F")
            }
            words.append("-d \(fishQuoted(option.summary))")
            return "  " + words.joined(separator: " ")
        }
        return """
        for command in \(commands.joined(separator: " "))
          complete -c $command -e
          complete -c $command -f
        \(lines.joined(separator: "\n"))
          complete -c $command -n '__fish_is_first_arg' -a '\(commandWords.joined(separator: " "))'
        end

        """
    }

    /// zsh と bash の，単一引用符で囲む書き方．
    private static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func fishQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'"
    }
}
