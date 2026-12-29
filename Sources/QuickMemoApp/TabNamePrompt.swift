import AppKit

/// タブに付ける名前を尋ねる．
struct TabNamePrompt: Equatable {
    private static let fieldSize = NSSize(width: 260, height: 24)

    /// 今付けている名前．付けていなければ空．
    let currentName: String
    /// ターミナルが付けたタブの名前．
    let automaticName: String

    @MainActor
    func makeAlert() -> (alert: NSAlert, field: NSTextField) {
        let field = NSTextField(frame: NSRect(origin: .zero, size: Self.fieldSize))
        field.stringValue = currentName
        field.placeholderString = automaticName
        let alert = NSAlert()
        alert.messageText = L10n.tr(ja: "タブの名前を変更", en: "Rename This Tab")
        alert.informativeText = L10n.tr(
            ja: "メモの一覧，書き出し，ノートの見出しに使います．ターミナルのタブの名前は変わりません．空にすると，ターミナルが付けた名前に戻ります．",
            en: "Used in the memo list, exports, and note headings. The tab in your terminal is not renamed. "
                + "Leave it empty to use the name from the terminal."
        )
        alert.accessoryView = field
        alert.addButton(withTitle: L10n.tr(ja: "変更", en: "Rename"))
        alert.addButton(withTitle: L10n.tr(ja: "キャンセル", en: "Cancel")).keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = field
        return (alert, field)
    }

    /// - Returns: 入力された名前．取りやめたときは nil．
    @MainActor
    func ask() -> String? {
        activateCurrentApp()
        let (alert, field) = makeAlert()
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }
}
