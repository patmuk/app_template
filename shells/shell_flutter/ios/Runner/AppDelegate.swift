import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var backgroundTime: BackgroundTimeChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BackgroundTimeChannel") {
      backgroundTime = BackgroundTimeChannel(messenger: registrar.messenger())
    }
  }
}

/// The time the core's write on the way out needs (Dart's
/// `PlatformBackgroundTime`): iOS suspends an app right after it entered the
/// background, and Dart has no call that asks for more time. Once Dart armed
/// it (the core started), each entry into the background takes a background
/// task here, synchronously – before Dart even hears that the app left –, and
/// each `release` from Dart, sent when the core answered its `background`,
/// ends the oldest one. The OS's expiry ends a task Dart never released.
final class BackgroundTimeChannel {
  private let channel: FlutterMethodChannel
  private var armed = false
  private var held: [BackgroundTask] = []

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.myapp/background_time", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "arm":
        self?.armed = true
        result(nil)
      case "release":
        self?.releaseOldest()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    NotificationCenter.default.addObserver(
      forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.hold() }
  }

  private func hold() {
    guard armed else { return }
    held.append(BackgroundTask("myapp.background"))
  }

  private func releaseOldest() {
    guard !held.isEmpty else { return }
    held.removeFirst().end()
  }
}

/// A background task, ended by `end` or by the OS's expiry, once.
private final class BackgroundTask {
  private var task = UIBackgroundTaskIdentifier.invalid

  init(_ name: String) {
    task = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
  }

  func end() {
    guard task != .invalid else { return }
    UIApplication.shared.endBackgroundTask(task)
    task = .invalid
  }
}
