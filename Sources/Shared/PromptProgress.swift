import Foundation

/// タブで動いている AI CLI の状態．CLI のフックが，処理を始めたときと終えたときに知らせる．
public struct AgentActivity: Codable, Sendable, Equatable {
    public enum State: String, Codable, Sendable, CaseIterable {
        case running
        case done
        /// AI CLI を終了した．
        case idle
    }

    public var state: State
    public var since: Date

    public init(state: State, since: Date) {
        self.state = state
        self.since = since
    }
}

/// タブの指示が，どこまで進んでいるか．
public struct PromptProgress: Codable, Sendable, Equatable {
    /// `--json` の出力にそのまま使う．
    public enum Stage: String, Codable, Sendable {
        /// まだ送っていないチェック項目がある．
        case staged
        /// AI CLI が処理している．
        case inFlight
        /// 処理を終え，残りの項目もない．
        case done
    }

    public var stage: Stage
    public var openTaskCount: Int
    /// 処理を始めたか，終えた時刻．AI CLI から知らせがなければ nil．
    public var since: Date?

    /// 送信待ちはチェックリストから，処理中と完了は AI CLI からの知らせで決める．
    /// - Returns: チェックリストも，AI CLI からの知らせもなければ nil．
    public init?(openTaskCount: Int, completedTaskCount: Int, agent: AgentActivity?) {
        if agent?.state == .running {
            stage = .inFlight
        } else if openTaskCount > 0 {
            stage = .staged
        } else if completedTaskCount > 0 || agent?.state == .done {
            stage = .done
        } else {
            return nil
        }
        self.openTaskCount = openTaskCount
        since = agent?.since
    }

    public init?(session: MemoSession) {
        let boxes = session.pages.flatMap { ChecklistOutline($0.text).allItems }.filter { $0.boxOffset != nil }
        let openCount = boxes.filter { !$0.isChecked }.count
        self.init(openTaskCount: openCount, completedTaskCount: boxes.count - openCount, agent: session.agent)
    }

    /// 一覧に出す短い説明．
    public func text(now: Date = Date()) -> String {
        let left = openTaskCount == 0 ? nil : L10n.tr(ja: "残り\(openTaskCount)件", en: "\(openTaskCount) left")
        let elapsed = since.map { Self.elapsedText(from: $0, to: now) }
        switch stage {
        case .staged:
            return left ?? ""
        case .inFlight:
            let running = [L10n.tr(ja: "処理中", en: "In flight"), elapsed].compactMap { $0 }.joined(separator: " ")
            return [running, left].compactMap { $0 }.joined(separator: L10n.tr(ja: "・", en: ", "))
        case .done:
            guard let elapsed else { return L10n.tr(ja: "完了", en: "Done") }
            return L10n.tr(ja: "完了 \(elapsed)前", en: "Done \(elapsed) ago")
        }
    }

    private static func elapsedText(from start: Date, to now: Date) -> String {
        let minutesPerHour = 60
        let hoursPerDay = 24
        let minutes = max(0, Int(now.timeIntervalSince(start) / 60))
        if minutes == 0 { return L10n.tr(ja: "1分未満", en: "<1 min") }
        if minutes < minutesPerHour { return L10n.tr(ja: "\(minutes)分", en: "\(minutes) min") }
        let hours = minutes / minutesPerHour
        if hours < hoursPerDay { return L10n.tr(ja: "\(hours)時間", en: "\(hours) h") }
        return L10n.tr(ja: "\(hours / hoursPerDay)日", en: "\(hours / hoursPerDay) d")
    }
}
