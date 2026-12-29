import AppKit
import CoreText

/// メモの紙や板の見た目．すべてのメモで共通．
enum MemoTheme: String, CaseIterable, Sendable {
    case standard
    case stickyNote
    case whiteboard
    case blackboard
    case dotGrid
    case indexCard
    case blueprint
    case terminal

    var displayName: String {
        switch self {
        case .standard: return L10n.tr(ja: "標準", en: "Standard")
        case .stickyNote: return L10n.tr(ja: "付箋", en: "Sticky Note")
        case .whiteboard: return L10n.tr(ja: "ホワイトボード", en: "Whiteboard")
        case .blackboard: return L10n.tr(ja: "黒板", en: "Blackboard")
        case .dotGrid: return L10n.tr(ja: "ドット方眼", en: "Dot Grid")
        case .indexCard: return L10n.tr(ja: "情報カード", en: "Index Card")
        case .blueprint: return L10n.tr(ja: "設計図", en: "Blueprint")
        case .terminal: return L10n.tr(ja: "ターミナル風", en: "Terminal")
        }
    }
}

/// テーマの書体．同梱の書体は，使うときに初めて読み込む．
@MainActor
enum MemoTypeface {
    case system
    case monospaced
    case named(String)

    private static let fontFolder = "Fonts"
    /// 読み込めなかった書体．入力のたびに試し直さない．
    private static var unavailableNames: Set<String> = []

    /// 太字の書体があるか．ないときは，線を太くして表す．
    var hasBold: Bool {
        if case .named = self { return false }
        return true
    }

    static let yomogi = named("Yomogi-Regular")
    static let kleeOne = named("KleeOne-Regular")
    static let yuseiMagic = named("YuseiMagic-Regular")
    /// macOS に付属する丸ゴシック．
    static let maruGothic = named("HiraMaruProN-W4")

    /// 標準の線が太い書体か．太くしすぎると，画数の多い文字がつぶれる．
    var regularIsHeavy: Bool {
        guard case .named(let name) = self else { return false }
        return name.hasPrefix("YuseiMagic") || name.hasPrefix("HiraMaru")
    }

    func font(size: CGFloat, isBold: Bool = false) -> NSFont {
        // semibold では，日本語の文字が標準とほとんど同じ太さになる．
        let weight: NSFont.Weight = isBold ? .bold : .regular
        switch self {
        case .system:
            return .systemFont(ofSize: size, weight: weight)
        case .monospaced:
            return .monospacedSystemFont(ofSize: size, weight: weight)
        case .named(let name):
            return Self.bundledFont(name, size: size) ?? .systemFont(ofSize: size, weight: weight)
        }
    }

    private static func bundledFont(_ name: String, size: CGFloat) -> NSFont? {
        if let font = NSFont(name: name, size: size) { return font }
        guard !unavailableNames.contains(name) else { return nil }

        var error: Unmanaged<CFError>?
        if let url = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: fontFolder),
           CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error),
           let font = NSFont(name: name, size: size)
        {
            return font
        }
        let reason = error.map { String(describing: $0.takeRetainedValue()) } ?? "not found"
        NSLog("QuickMemo: could not load the font %@: %@", name, reason)
        unavailableNames.insert(name)
        return nil
    }
}

/// テーマ，カラーラベル，外観から決まる，メモの色と書体．
@MainActor
struct MemoStyle {
    enum Pattern {
        case none
        case rules(NSColor)
        case dots(NSColor)
        case grid(minor: NSColor, major: NSColor)
    }

    private static let lineSpacing: CGFloat = 4
    /// 行の高さがもともと大きい書体に使う行間．
    private static let tightLineSpacing: CGFloat = 2
    private static let pitchScale: CGFloat = 1.75

    /// 背景の色．nil なら，標準の半透明の背景を使う．
    private(set) var paper: NSColor?
    private(set) var pattern = Pattern.none
    /// 板の枠．
    private(set) var frame: NSColor?
    /// 見出し部分の下に引く線．
    private(set) var headerLine: NSColor?
    /// カラーラベルの色．「標準」のラベルでは nil．
    private(set) var label: NSColor?
    /// 紙の色でラベルを表すときは，上端の線を出さない．
    private(set) var showsLabelStrip = true
    /// システムの外観にかかわらず，暗い背景で表示するか．
    private(set) var isAlwaysDark = false
    /// 文字を罫線や方眼にそろえるため，行の高さを固定するか．
    private(set) var isPitchFixed = false

    private(set) var ink = NSColor.labelColor
    private(set) var secondaryInk = NSColor.secondaryLabelColor
    private(set) var faintInk = NSColor.tertiaryLabelColor
    private(set) var placeholder = NSColor.placeholderTextColor
    private(set) var heading = NSColor.labelColor
    /// 編集モードで見出しの前に付く「#」．
    private(set) var headingMark = NSColor.controlAccentColor
    private(set) var accent = NSColor.controlAccentColor
    private(set) var done = NSColor.systemGreen
    private(set) var warning = NSColor.systemOrange
    private(set) var link = NSColor.linkColor
    private(set) var border = NSColor.separatorColor
    private(set) var pillBackground = NSColor.quaternaryLabelColor.withAlphaComponent(0.14)
    private(set) var editorCodeBackground = NSColor.quaternaryLabelColor.withAlphaComponent(0.22)
    /// 表示中に外観が切り替わっても追従する色．
    private(set) var codeBackground = NSColor(name: nil) { appearance in
        appearance.isDark ? NSColor.white.withAlphaComponent(0.13) : NSColor.black.withAlphaComponent(0.06)
    }

    private(set) var typeface = MemoTypeface.system
    /// 太字の書体がないときの線の太さ．文字の大きさに対する割合（%）で，負の値は塗りも残す．
    private var boldStrokeWidth: CGFloat = 0

    init(theme: MemoTheme, colorTag: MemoColorTag, isDark: Bool) {
        // 暗い画面で白い板だけがまぶしくならないよう，黒板に変える．
        let theme = theme == .whiteboard && isDark ? .blackboard : theme
        switch theme {
        case .standard:
            label = Self.systemLabel(colorTag)
        case .stickyNote:
            applyStickyNote(colorTag, isDark: isDark)
        case .whiteboard:
            paper = NSColor(hex: 0xFBFCFD)
            frame = NSColor(hex: 0xC6CDD5)
            typeface = .yuseiMagic
            apply(ink: 0x20262E, secondary: 0x59636F, accent: 0x1769D2, heading: 0x1769D2, colorTag, isDark: false)
        case .blackboard:
            isAlwaysDark = true
            paper = NSColor(hex: 0x24483C)
            frame = NSColor(hex: 0x86673F)
            typeface = .kleeOne
            apply(ink: 0xF1F0E6, secondary: 0xBACBC0, accent: 0xF6D56B, heading: 0xF6D56B, colorTag, isDark: true)
        case .dotGrid:
            paper = NSColor(hex: isDark ? 0x17191C : 0xFDFDFB)
            pattern = .dots(NSColor(hex: isDark ? 0x474D55 : 0xC3CBD5))
            isPitchFixed = true
            typeface = .kleeOne
            if isDark {
                apply(ink: 0xE6E8EB, secondary: 0xA3AAB3, accent: 0x8DBBEA, heading: 0x8DBBEA, colorTag, isDark: true)
            } else {
                apply(ink: 0x2B2F36, secondary: 0x606874, accent: 0x2B66A8, heading: 0x2B66A8, colorTag, isDark: false)
            }
        case .indexCard:
            paper = NSColor(hex: isDark ? 0x222428 : 0xFFFFFF)
            typeface = .maruGothic
            if isDark {
                apply(ink: 0xE8E9EC, secondary: 0xA9AEB6, accent: 0x8DBBEA, heading: 0xE8E9EC, colorTag, isDark: true)
            } else {
                apply(ink: 0x2A2D33, secondary: 0x626872, accent: 0x2B66A8, heading: 0x2A2D33, colorTag, isDark: false)
            }
            headerLine = label ?? NSColor(hex: isDark ? 0xE07A7E : 0xDB5B61)
        case .blueprint:
            isAlwaysDark = true
            paper = NSColor(hex: 0x17375E)
            pattern = .grid(minor: .white.withAlphaComponent(0.055), major: .white.withAlphaComponent(0.13))
            isPitchFixed = true
            typeface = .kleeOne
            apply(ink: 0xEAF2FB, secondary: 0xAFC6DF, accent: 0x8FD0FF, heading: 0xFFFFFF, colorTag, isDark: true)
        case .terminal:
            isAlwaysDark = true
            paper = NSColor(hex: 0x0F1216)
            typeface = .monospaced
            apply(ink: 0xD5DAE0, secondary: 0x949DA8, accent: 0x5FD38A, heading: 0x5FD38A, colorTag, isDark: true)
        }
    }

    /// 付箋は，カラーラベルを紙の色で表す．
    private mutating func applyStickyNote(_ colorTag: MemoColorTag, isDark: Bool) {
        let paperHex: UInt32
        switch colorTag {
        case .none: paperHex = isDark ? 0x4A4018 : 0xFFF3A8
        case .blue: paperHex = isDark ? 0x1F3B53 : 0xCFE6FB
        case .green: paperHex = isDark ? 0x2B4525 : 0xD3EFC6
        case .amber: paperHex = isDark ? 0x573511 : 0xFFD9A0
        case .red: paperHex = isDark ? 0x562C2D : 0xFBD0D0
        case .purple: paperHex = isDark ? 0x3F3158 : 0xE4D8F8
        }
        paper = NSColor(hex: paperHex)
        isPitchFixed = true
        showsLabelStrip = false
        typeface = .yomogi
        if isDark {
            apply(ink: 0xF5EDCF, secondary: 0xD0C6A4, accent: 0xF3CC66, heading: 0xF3CC66, colorTag, isDark: true)
        } else {
            apply(ink: 0x3A3320, secondary: 0x5F563B, accent: 0x245A9C, heading: 0x245A9C, colorTag, isDark: false)
        }
        // ラベルは紙の色で分かるため，見出しの色は変えない．
        heading = accent
        headingMark = accent
        pattern = .rules(ink.withAlphaComponent(isDark ? 0.17 : 0.18))
    }

    private mutating func apply(
        ink inkHex: UInt32,
        secondary: UInt32,
        accent accentHex: UInt32,
        heading headingHex: UInt32,
        _ colorTag: MemoColorTag,
        isDark: Bool
    ) {
        ink = NSColor(hex: inkHex)
        secondaryInk = NSColor(hex: secondary)
        faintInk = secondaryInk.withAlphaComponent(0.8)
        placeholder = secondaryInk.withAlphaComponent(0.8)
        accent = NSColor(hex: accentHex)
        done = NSColor(hex: isDark ? 0x9BE09A : 0x1C6B34)
        warning = NSColor(hex: isDark ? 0xFFC069 : 0x9A4500)
        link = NSColor(hex: isDark ? 0x9CCBFF : 0x1A55A5)
        border = ink.withAlphaComponent(0.25)
        pillBackground = ink.withAlphaComponent(0.08)
        editorCodeBackground = ink.withAlphaComponent(isDark ? 0.07 : 0.045)
        codeBackground = ink.withAlphaComponent(isDark ? 0.09 : 0.07)
        // 暗い背景では，標準の文字が太めに見えるため，差が分かるようにさらに太くする．
        boldStrokeWidth = typeface.regularIsHeavy ? (isDark ? -5.5 : -4) : (isDark ? -6.5 : -4.8)
        label = Self.label(colorTag, isDark: isDark)
        heading = label ?? NSColor(hex: headingHex)
        headingMark = label ?? accent
    }

    private static func systemLabel(_ colorTag: MemoColorTag) -> NSColor? {
        switch colorTag {
        case .none: return nil
        case .blue: return .systemBlue
        case .green: return .systemGreen
        case .amber: return .systemOrange
        case .red: return .systemRed
        case .purple: return .systemPurple
        }
    }

    /// 見出しの文字にも使うため，背景に対して読める濃さにした色．
    private static func label(_ colorTag: MemoColorTag, isDark: Bool) -> NSColor? {
        switch colorTag {
        case .none: return nil
        case .blue: return NSColor(hex: isDark ? 0x9CCBFF : 0x1769D2)
        case .green: return NSColor(hex: isDark ? 0x9BE09A : 0x1E7B3A)
        case .amber: return NSColor(hex: isDark ? 0xFFC266 : 0xA25700)
        case .red: return NSColor(hex: isDark ? 0xFFA49E : 0xC62828)
        case .purple: return NSColor(hex: isDark ? 0xD6BAFF : 0x7B3FC4)
        }
    }

    // MARK: - 文字

    var appearance: NSAppearance? {
        isAlwaysDark ? NSAppearance(named: .darkAqua) : nil
    }

    func textAttributes(size: CGFloat, isBold: Bool = false) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [.font: typeface.font(size: size, isBold: isBold)]
        if isBold && !typeface.hasBold {
            attributes[.strokeWidth] = boldStrokeWidth
        }
        return attributes
    }

    func placeholderAttributes(fontSize: CGFloat) -> [NSAttributedString.Key: Any] {
        var attributes = textAttributes(size: fontSize)
        attributes[.foregroundColor] = placeholder
        if isPitchFixed {
            attributes[.paragraphStyle] = paragraphStyle(fontSize: fontSize)
        }
        return attributes
    }

    /// 番号付きリストの番号．標準の書体では，桁の幅をそろえる．
    func numberFont(size: CGFloat) -> NSFont {
        if case .system = typeface {
            return .monospacedDigitSystemFont(ofSize: size, weight: .regular)
        }
        return typeface.font(size: size)
    }

    func codeFont(size: CGFloat) -> NSFont {
        .monospacedSystemFont(ofSize: max(10, size - 0.5), weight: .regular)
    }

    /// 罫線や方眼の間隔．行の高さを固定しないテーマでは nil．
    func pitch(fontSize: CGFloat) -> CGFloat? {
        isPitchFixed ? (fontSize * Self.pitchScale).rounded() : nil
    }

    func paragraphStyle(fontSize: CGFloat) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        if let pitch = pitch(fontSize: fontSize) {
            style.minimumLineHeight = pitch
            style.maximumLineHeight = pitch
        } else {
            style.lineSpacing = freeLineSpacing
        }
        return style
    }

    /// 行の高さを固定しない段落の行間．
    var freeLineSpacing: CGFloat {
        typeface.hasBold ? Self.lineSpacing : Self.tightLineSpacing
    }
}

/// 紙や板の描き方．メモと，設定画面の見本で共用する．座標は上から下へ向かう．
@MainActor
struct MemoPaperDrawing {
    private static let ruleWidth: CGFloat = 1
    private static let dotSize: CGFloat = 1.6
    private static let frameWidth: CGFloat = 3
    /// 枠の内側の角の丸み．ウインドウの角の丸みに合わせる．
    private static let frameCornerRadius: CGFloat = {
        if #available(macOS 26.0, *) { return 13 }
        return 7
    }()
    private static let headerLineWidth: CGFloat = 2
    /// 濃い線を引く間隔（方眼の数）．
    private static let majorGridInterval = 4

    let style: MemoStyle

    func fillPaper(_ rect: NSRect) {
        style.paper?.setFill()
        if style.paper != nil { rect.fill() }
    }

    /// 見出し部分の下の線．テーマに線がなくても，文字が見出し部分に隠れている間は細い線で区切る．
    func drawHeaderLine(in body: NSRect, isScrolled: Bool = false) {
        guard let color = style.headerLine ?? (isScrolled ? style.border : nil) else { return }
        let width = style.headerLine == nil ? Self.ruleWidth : Self.headerLineWidth
        color.setFill()
        NSRect(x: body.minX, y: body.minY, width: body.width, height: width).fill()
    }

    func drawFrame(_ rect: NSRect) {
        guard let frame = style.frame else { return }
        // 角はウインドウの形で切り取られるため，外側は四角いまま塗る．
        let path = NSBezierPath(rect: rect)
        path.append(NSBezierPath(
            roundedRect: rect.insetBy(dx: Self.frameWidth, dy: Self.frameWidth),
            xRadius: Self.frameCornerRadius, yRadius: Self.frameCornerRadius
        ))
        path.windingRule = .evenOdd
        frame.setFill()
        path.fill()
    }

    /// 罫線や方眼を描く．origin は1行目の左上．rules は，罫線の位置が等間隔でないときに渡す．
    func drawPattern(in body: NSRect, origin: NSPoint, pitch: CGFloat, rules: [CGFloat]? = nil) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        body.clip()

        let rows = Self.positions(from: origin.y, by: pitch, in: body.minY...body.maxY)
        let columns = Self.positions(from: origin.x, by: pitch, in: body.minX...body.maxX)
        switch style.pattern {
        case .none:
            return
        case .rules(let color):
            color.setFill()
            for y in rules ?? rows.map(\.value) where y > body.minY + Self.ruleWidth {
                horizontalLine(at: y, in: body).fill()
            }
        case .dots(let color):
            color.setFill()
            for row in rows {
                for column in columns {
                    NSBezierPath(ovalIn: NSRect(
                        x: column.value - Self.dotSize / 2, y: row.value - Self.dotSize / 2,
                        width: Self.dotSize, height: Self.dotSize
                    )).fill()
                }
            }
        case .grid(let minor, let major):
            for row in rows {
                (row.index.isMultiple(of: Self.majorGridInterval) ? major : minor).setFill()
                horizontalLine(at: row.value, in: body).fill()
            }
            for column in columns {
                (column.index.isMultiple(of: Self.majorGridInterval) ? major : minor).setFill()
                NSRect(x: column.value, y: body.minY, width: Self.ruleWidth, height: body.height).fill()
            }
        }
    }

    private func horizontalLine(at y: CGFloat, in body: NSRect) -> NSRect {
        NSRect(x: body.minX, y: y - Self.ruleWidth, width: body.width, height: Self.ruleWidth)
    }

    /// 基準の位置から等間隔に並べた，範囲内の位置．
    private static func positions(
        from origin: CGFloat, by pitch: CGFloat, in range: ClosedRange<CGFloat>
    ) -> [(index: Int, value: CGFloat)] {
        let first = Int(((range.lowerBound - origin) / pitch).rounded(.up))
        let last = Int(((range.upperBound - origin) / pitch).rounded(.down))
        guard first <= last else { return [] }
        return (first...last).map { ($0, origin + CGFloat($0) * pitch) }
    }
}

/// 設定画面でテーマを選ぶための，小さな見本．
@MainActor
final class ThemeSampleView: NSView {
    private static let fontSize: CGFloat = 13
    private static let headerHeight: CGFloat = 9
    private static let textStart = NSPoint(x: 10, y: 14)

    var style: MemoStyle? {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let style else { return }
        if style.paper == nil {
            NSColor.windowBackgroundColor.setFill()
            bounds.fill()
        }
        let drawing = MemoPaperDrawing(style: style)
        let body = NSRect(
            x: 0, y: Self.headerHeight, width: bounds.width, height: max(0, bounds.height - Self.headerHeight)
        )
        drawing.fillPaper(bounds)
        if let pitch = style.pitch(fontSize: Self.fontSize) {
            drawing.drawPattern(in: body, origin: Self.textStart, pitch: pitch)
        }
        drawing.drawHeaderLine(in: body)
        drawing.drawFrame(bounds)

        var attributes = style.textAttributes(size: Self.fontSize)
        attributes[.foregroundColor] = style.ink
        attributes[.paragraphStyle] = style.paragraphStyle(fontSize: Self.fontSize)
        (L10n.tr(ja: "メモ Aa", en: "Memo Aa") as NSString).draw(at: Self.textStart, withAttributes: attributes)
    }
}

/// テーマの紙や板を，メモの一番下に描く．標準のテーマでは隠す．
@MainActor
final class MemoPaperView: NSView {
    private static let minimumBodyHeight: CGFloat = 8

    private let headerHeight: CGFloat
    private let editor: NSTextView
    private let preview: NSTextView

    private(set) var style: MemoStyle
    private var fontSize: CGFloat = 14

    init(headerHeight: CGFloat, editor: NSTextView, preview: NSTextView, style: MemoStyle) {
        self.headerHeight = headerHeight
        self.editor = editor
        self.preview = preview
        self.style = style
        super.init(frame: .zero)
        isHidden = style.paper == nil
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    // クリックやドラッグの扱いを，標準のテーマと変えない．
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    func update(style: MemoStyle, fontSize: CGFloat) {
        self.style = style
        self.fontSize = fontSize
        isHidden = style.paper == nil
        needsDisplay = true
    }

    /// 罫線を文字と一緒に動かす．
    func follow(_ scrollView: NSScrollView) {
        let center = NotificationCenter.default
        scrollView.contentView.postsBoundsChangedNotifications = true
        center.addObserver(
            self, selector: #selector(contentDidMove),
            name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )
        guard let documentView = scrollView.documentView else { return }
        documentView.postsFrameChangedNotifications = true
        center.addObserver(
            self, selector: #selector(contentDidMove),
            name: NSView.frameDidChangeNotification, object: documentView
        )
    }

    @objc private func contentDidMove() {
        if !isHidden { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let body = NSRect(
            x: 0, y: headerHeight, width: bounds.width, height: max(0, bounds.height - headerHeight)
        )
        let drawing = MemoPaperDrawing(style: style)
        drawing.fillPaper(bounds)
        // 折りたたむと，端数の分だけ本文の領域が残ることがある．
        if body.height > Self.minimumBodyHeight {
            drawPattern(drawing, in: body)
            let scrollY = visibleTextView.enclosingScrollView?.contentView.bounds.minY ?? 0
            drawing.drawHeaderLine(in: body, isScrolled: scrollY > visibleTextView.textContainerInset.height)
        }
        drawing.drawFrame(bounds)
    }

    private var visibleTextView: NSTextView {
        editor.isHiddenOrHasHiddenAncestor && !preview.isHiddenOrHasHiddenAncestor ? preview : editor
    }

    private func drawPattern(_ drawing: MemoPaperDrawing, in body: NSRect) {
        guard let pitch = style.pitch(fontSize: fontSize) else { return }
        let textView = visibleTextView
        var origin = convert(textView.textContainerOrigin, from: textView)
        let rules = textView === preview ? previewRules(origin: origin.y, pitch: pitch, in: body) : nil
        origin.x += textView.textContainer?.lineFragmentPadding ?? 0
        drawing.drawPattern(in: body, origin: origin, pitch: pitch, rules: rules)
    }

    /// 閲覧モードの罫線．表やコードで行がずれるため，実際の行の位置に合わせ，表やコードには引かない．
    private func previewRules(origin: CGFloat, pitch: CGFloat, in body: NSRect) -> [CGFloat] {
        guard let layoutManager = preview.layoutManager, let container = preview.textContainer,
              let storage = preview.textStorage
        else { return [] }
        let visible = NSRect(
            x: 0, y: body.minY - origin - pitch * 2, width: container.size.width, height: body.height + pitch * 4
        )
        // 1行目の上にも引く．
        var rules: [CGFloat] = [0]
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: container)
        // 直前の罫線．表やコードの直後では nil．
        var previous: CGFloat? = glyphs.location == 0 ? 0 : nil
        var bottom: CGFloat = 0
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, range, _ in
            let index = layoutManager.characterIndexForGlyph(at: range.location)
            let paragraph = storage.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle
            if let previous {
                rules += Self.fillers(from: previous, by: pitch, to: rect.minY)
            }
            bottom = rect.maxY
            guard paragraph?.maximumLineHeight == pitch else {
                previous = nil
                return
            }
            rules.append(rect.minY + pitch)
            previous = rect.minY + pitch
        }
        // 文章の下の余白にも続ける．
        rules += Self.fillers(from: previous ?? bottom, by: pitch, to: body.maxY - origin)
        return rules.map { $0 + origin }
    }

    private static func fillers(from start: CGFloat, by pitch: CGFloat, to end: CGFloat) -> [CGFloat] {
        let tolerance: CGFloat = 0.5
        return Array(stride(from: start + pitch, through: end + tolerance, by: pitch))
    }
}

extension NSAppearance {
    var isDark: Bool {
        bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
