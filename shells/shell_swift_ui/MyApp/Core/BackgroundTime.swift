import UIKit

/// The time the OS lets the app run after it left the foreground: without
/// a hold, iOS suspends the app right away, and a write still running is
/// cut off.
protocol BackgroundTime {
    /// Keeps the app running from now until the hold is released or the OS
    /// takes the time back, whichever comes first.
    func hold(_ name: String) -> any BackgroundHold
}

/// One hold on the app's background time.
protocol BackgroundHold: AnyObject {
    /// Lets the OS suspend the app. Once: a later call does nothing.
    func release()
}

/// UIKit's background task, on the iPhone and in the Mac app (Catalyst)
/// alike – a Mac app is not suspended, so there it holds nothing that
/// matters.
struct UIKitBackgroundTime: BackgroundTime {
    func hold(_ name: String) -> any BackgroundHold { UIKitBackgroundTask(name) }
}

/// A background task, ended by `release` or by the OS's expiry, once.
private final class UIKitBackgroundTask: BackgroundHold {
    private var task = UIBackgroundTaskIdentifier.invalid

    init(_ name: String) {
        // The OS takes the time back: the task must end there, or iOS kills
        // the app. The write may still finish if the app is not suspended.
        task = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.release() }
    }

    func release() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
