import AppKit

/// 制約と却下案を，メモのタブで作業しているリポジトリごとに記録する．
@MainActor
final class DecisionKeeper {
    struct Listing {
        var repositoryName: String
        var decisions: [Decision]
    }

    private let file: DecisionVaultFile
    /// タブで作業しているフォルダ．
    private let workingFolder: (String) -> String?

    init(file: DecisionVaultFile = DecisionVaultFile(), workingFolder: @escaping (String) -> String?) {
        self.file = file
        self.workingFolder = workingFolder
    }

    var hasRecords: Bool { file.exists }

    /// - Returns: 新しく記録した数．記録済みのものは数えない．
    func record(_ entries: [DecisionParser.Entry], for contextID: String) throws -> Int {
        for entry in entries {
            // 記録は長く残り，AI に渡すこともあるため，メモの保存を許可していても記録しない．
            if let secret = SecretDetector.find(in: entry.text) { throw DecisionError.secret(secret) }
        }
        let location = try location(of: contextID)
        var vault = try file.load()
        let count = vault.add(entries, directory: location.commonDirectory, name: location.repositoryName)
        if count > 0 { try file.save(vault) }
        return count
    }

    func listing(for contextID: String) throws -> Listing {
        let location = try location(of: contextID)
        return Listing(
            repositoryName: location.repositoryName, decisions: try file.load().decisions(in: location.commonDirectory)
        )
    }

    func remove(_ decisions: [Decision], for contextID: String) throws {
        let location = try location(of: contextID)
        var vault = try file.load()
        vault.remove(Set(decisions.map(\.id)), directory: location.commonDirectory)
        try file.save(vault)
    }

    /// - Returns: ノートに書き加えた数．すでに書かれているものは数えない．
    func export(_ decisions: [Decision], for contextID: String) throws -> Int {
        guard let folder = AppPreferences.shared.noteFolder else { throw NoteFolderNotSetError() }
        let archive = NoteArchive(folder: folder, addsMetadata: AppPreferences.shared.addsNoteMetadata)
        return try archive.appendDecisions(decisions, at: location(of: contextID))
    }

    private func location(of contextID: String) throws -> GitLocation {
        guard let folder = workingFolder(contextID) else { throw DecisionError.unknownFolder }
        guard let location = GitLocation(folder: folder) else { throw DecisionError.notARepository(folder) }
        return location
    }
}

enum DecisionError: LocalizedError, Equatable {
    case unknownFolder
    case notARepository(String)
    case secret(SecretKind)
    case excludedMemo

    var errorDescription: String? {
        switch self {
        case .unknownFolder:
            return L10n.tr(
                ja: "タブで作業しているフォルダが分かりません．リポジトリのフォルダで !m を実行してから，もう一度試してください",
                en: "The working folder of this tab is unknown. Run !m in the repository's folder, then try again"
            )
        case .notARepository(let path):
            return L10n.tr(ja: "Git のリポジトリではありません: \(path)", en: "This is not a Git repository: \(path)")
        case .secret(let kind):
            return L10n.tr(
                ja: "\(kind.displayName)が含まれています．取り除いてから記録してください",
                en: "It contains a \(kind.displayName). Remove it, then record again"
            )
        case .excludedMemo:
            return L10n.tr(
                ja: "「保存しない」にしたメモの内容は，Mac に記録しません", en: "This memo is set to not be saved, so nothing is recorded"
            )
        }
    }
}

/// 記録した制約と却下案を，どう使うかを選ぶ．
struct DecisionPrompt {
    enum Choice: Equatable {
        case attach([Decision])
        case export([Decision])
        case delete([Decision])
        case cancel
    }

    let repositoryName: String
    let decisions: [Decision]

    @MainActor
    func makeAlert() -> (alert: NSAlert, list: CheckboxList) {
        let alert = NSAlert()
        alert.messageText = L10n.tr(ja: "「\(repositoryName)」の制約と却下案", en: "Constraints and Dead-Ends of “\(repositoryName)”")
        alert.informativeText = L10n.tr(
            ja: "「メモに加える」は，選んだものを2〜3行にまとめてカーソルの位置に入れます．送る前に書き直せます．",
            en: "Add to Memo puts a summary of 2–3 lines at the cursor. You can edit it before sending."
        )
        let titles = [
            L10n.tr(ja: "メモに加える", en: "Add to Memo"), L10n.tr(ja: "ノートへ書き出す", en: "Export to Notes"),
            L10n.tr(ja: "削除…", en: "Delete…"),
        ]
        let buttons = titles.map { alert.addButton(withTitle: $0) }
        alert.addButton(withTitle: L10n.tr(ja: "キャンセル", en: "Cancel")).keyEquivalent = "\u{1b}"
        let list = CheckboxList(
            items: decisions.map { CheckboxList.Item(id: $0.id.uuidString, title: $0.title) }, isSelected: true
        ) { count in
            buttons.forEach { $0.isEnabled = count > 0 }
        }
        alert.accessoryView = list
        return (alert, list)
    }

    @MainActor
    func ask() -> Choice {
        activateCurrentApp()
        let (alert, list) = makeAlert()
        let response = alert.runModal()
        let ids = Set(list.selectedIDs)
        let selected = decisions.filter { ids.contains($0.id.uuidString) }
        switch response {
        case .alertFirstButtonReturn: return .attach(selected)
        case .alertSecondButtonReturn: return .export(selected)
        case .alertThirdButtonReturn: return .delete(selected)
        default: return .cancel
        }
    }

    /// 記録は元に戻せないため，消す前に確かめる．
    @MainActor
    static func confirmDeletion(count: Int) -> Bool {
        activateCurrentApp()
        let alert = NSAlert()
        alert.messageText = L10n.tr(
            ja: "\(count)件の記録を削除しますか？", en: count == 1 ? "Delete 1 record?" : "Delete \(count) records?"
        )
        alert.informativeText = L10n.tr(
            ja: "元に戻せません．書き出したノートは，そのまま残ります．", en: "This cannot be undone. Exported notes are kept."
        )
        alert.addButton(withTitle: L10n.tr(ja: "削除", en: "Delete")).hasDestructiveAction = true
        alert.addButton(withTitle: L10n.tr(ja: "キャンセル", en: "Cancel")).keyEquivalent = "\u{1b}"
        return alert.runModal() == .alertFirstButtonReturn
    }
}
