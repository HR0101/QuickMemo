import AppKit

/// 席を離れたと考えられるとき（画面のロック，スリープ，ユーザの切り替え）を知らせる．
@MainActor
final class LockObserver {
    /// macOS が画面をロックしたときの通知．公開された定数がないため，名前で指定する．
    static let screenIsLocked = Notification.Name("com.apple.screenIsLocked")

    private var tokens: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    init(
        systemCenter: NotificationCenter = DistributedNotificationCenter.default(),
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        onLock: @escaping @MainActor @Sendable () -> Void
    ) {
        let sources = [
            (systemCenter, Self.screenIsLocked),
            (workspaceCenter, NSWorkspace.willSleepNotification),
            (workspaceCenter, NSWorkspace.sessionDidResignActiveNotification),
        ]
        tokens = sources.map { center, name in
            let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { onLock() }
            }
            return (center, token)
        }
    }

    func stop() {
        tokens.forEach { $0.center.removeObserver($0.token) }
        tokens = []
    }
}
