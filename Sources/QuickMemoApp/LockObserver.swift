import AppKit

/// 席を離れたと考えられるとき（画面のロック，スリープ，ユーザの切り替え）を知らせる．
@MainActor
final class LockObserver: NSObject {
    /// macOS が画面をロックしたときの通知．公開された定数がないため，名前で指定する．
    static let screenIsLocked = Notification.Name("com.apple.screenIsLocked")

    private let systemCenter: NotificationCenter
    private let workspaceCenter: NotificationCenter
    private let onLock: () -> Void

    init(
        systemCenter: NotificationCenter = DistributedNotificationCenter.default(),
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        onLock: @escaping () -> Void
    ) {
        self.systemCenter = systemCenter
        self.workspaceCenter = workspaceCenter
        self.onLock = onLock
        super.init()

        let action = #selector(handleLock)
        if let distributed = systemCenter as? DistributedNotificationCenter {
            // QuickMemo が前面にない間も，溜めずにすぐ受け取る．
            distributed.addObserver(
                self, selector: action, name: Self.screenIsLocked, object: nil, suspensionBehavior: .deliverImmediately
            )
        } else {
            systemCenter.addObserver(self, selector: action, name: Self.screenIsLocked, object: nil)
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspaceCenter.addObserver(self, selector: action, name: name, object: nil)
        }
    }

    func stop() {
        systemCenter.removeObserver(self)
        workspaceCenter.removeObserver(self)
    }

    @objc private func handleLock() {
        onLock()
    }
}
