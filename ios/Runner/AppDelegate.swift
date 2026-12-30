import UIKit
import Flutter
import background_downloader
import AVFoundation
import Network

@UIApplicationMain
@objc class AppDelegate: FlutterAppDelegate {
  private var notifications: NChatNotifications?
  private var calls: NChatCalls?
  private var novaWorldWindowChannel: FlutterMethodChannel?
  private var updateChannel: FlutterMethodChannel?
  private var musicChannel: FlutterMethodChannel?
  private var musicEventChannel: FlutterEventChannel?
  private let musicEvents = MusicFocusEvents()
  private var nchatDeviceChannel: FlutterMethodChannel?
  private var musicInactiveObserver: NSObjectProtocol?
  private var musicInterruptionObserver: NSObjectProtocol?
  private var musicRouteObserver: NSObjectProtocol?
  private var nchatClipboardChannel: FlutterMethodChannel?
  private var voiceNoteChannel: FlutterMethodChannel?
  private var voiceNoteActive = false
  private var nchatLocation: NChatLocation?
  private let musicNetwork = NWPathMonitor()
  private var spatialAudio: SpatialAudioChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      AppDelegate.continueLaunchScreen(on: controller)
      configureUpdates(on: controller)
      configureVoiceNotes(on: controller)
      nchatLocation = NChatLocation(controller: controller)
      configureChatClipboard(on: controller)
      nchatDeviceChannel = configureNChatDevice(on: controller, monitor: musicNetwork)
      let account = FlutterMethodChannel(name: "nova/auth", binaryMessenger: controller.binaryMessenger)
      account.setMethodCallHandler { call, result in
        guard call.method == "openMail" else { result(FlutterMethodNotImplemented); return }
        UIApplication.shared.open(URL(string: "message://")!, options: [:]) { opened in result(opened) }
      }
      let channel = FlutterMethodChannel(
        name: "kumaanime.app/nova_world_window",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { [weak controller] call, result in
        guard call.method == "capture" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard let controller = controller else {
          result(FlutterError(code: "no_window", message: "Flutter window is unavailable", details: nil))
          return
        }
        result(AppDelegate.captureNovaWorldWindow(controller))
      }
      novaWorldWindowChannel = channel
      notifications = NChatNotifications(controller: controller)
      calls = NChatCalls(controller: controller)
      configureMusicFocus(on: controller)
      spatialAudio = SpatialAudioChannel(messenger: controller.binaryMessenger)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(_ application: UIApplication,
                            handleEventsForBackgroundURLSession identifier: String,
                            completionHandler: @escaping () -> Void) {
    if !BDPlugin.handleEventsForBackgroundURLSession(identifier: identifier, completionHandler: completionHandler) {
      super.application(application, handleEventsForBackgroundURLSession: identifier, completionHandler: completionHandler)
    }
  }

  private func configureUpdates(on controller: FlutterViewController) {
    let channel = FlutterMethodChannel(name: "kumaanime.app/nova_updates", binaryMessenger: controller.binaryMessenger)
    updateChannel = channel
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "platformInfo":
        let bundle = Bundle.main
        let sandbox = bundle.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        result([
          "architecture": "universal",
          "distribution": sandbox ? "testflight" : "appstore",
          "buildNumber": bundle.infoDictionary?["CFBundleVersion"] as? String ?? "",
        ])
      case "availableStorage":
        do {
          let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
          let values = try support.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
          result(values.volumeAvailableCapacityForImportantUsage)
        } catch {
          result(FlutterError(code: "storage", message: error.localizedDescription, details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func configureChatClipboard(on controller: FlutterViewController) {
    let clipboard = FlutterMethodChannel(name: "kumaanime.app/utils", binaryMessenger: controller.binaryMessenger)
    nchatClipboardChannel = clipboard
    clipboard.setMethodCallHandler { call, result in
      guard call.method == "readClipboardImage" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let image = UIPasteboard.general.image else {
        result(nil)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let data = image.pngData()
        DispatchQueue.main.async {
          guard let data = data, data.count <= 5 * 1024 * 1024 else {
            result(nil)
            return
          }
          result(FlutterStandardTypedData(bytes: data))
        }
      }
    }
  }

  private func configureVoiceNotes(on controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "app.kumaanime/voice-note", binaryMessenger: controller.binaryMessenger
    )
    voiceNoteChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(FlutterMethodNotImplemented); return }
      let session = AVAudioSession.sharedInstance()
      do {
        switch call.method {
        case "outputs":
          var outputs = ["speaker"]
          if UIDevice.current.userInterfaceIdiom == .phone { outputs.append("earpiece") }
          if session.currentRoute.outputs.contains(where: { [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType) }) ||
              session.availableInputs?.contains(where: { $0.portType == .bluetoothHFP }) == true {
            outputs.append("bluetooth")
          }
          result(outputs)
        case "activate", "routeCall":
          let output = call.arguments as? String
          let bluetooth = output == "bluetooth"
          let voiceNote = call.method == "activate"
          if voiceNote {
            self.voiceNoteActive = true
            if output == "automatic" {
              try session.setCategory(.playback, mode: .spokenAudio)
            } else {
              let options: AVAudioSession.CategoryOptions = bluetooth ? [.allowBluetooth, .allowBluetoothA2DP] : []
              try session.setCategory(.playAndRecord, mode: .default, options: options)
            }
            try session.setActive(true)
          }
          if output != "automatic" {
            let port: AVAudioSession.Port = bluetooth ? .bluetoothHFP : .builtInMic
            if let input = session.availableInputs?.first(where: { $0.portType == port }) {
              try session.setPreferredInput(input)
            }
            try session.overrideOutputAudioPort(output == "speaker" ? .speaker : .none)
          }
          let route = session.currentRoute.outputs.first?.portType
          switch output {
          case "earpiece": result(route == .builtInReceiver)
          case "speaker": result(route == .builtInSpeaker)
          case "bluetooth": result(route == .bluetoothHFP || route == .bluetoothA2DP || route == .bluetoothLE)
          default: result(true)
          }
        case "release":
          if self.voiceNoteActive {
            self.voiceNoteActive = false
            if session.category == .playAndRecord {
              try session.overrideOutputAudioPort(.none)
              try session.setPreferredInput(nil)
            }
            try session.setActive(false, options: .notifyOthersOnDeactivation)
            try session.setCategory(.playback, mode: .default)
          }
          result(nil)
        default: result(FlutterMethodNotImplemented)
        }
      } catch {
        result(FlutterError(code: "audio_device", message: error.localizedDescription, details: nil))
      }
    }
  }

  private func configureMusicFocus(on controller: FlutterViewController) {
    let messenger = controller.binaryMessenger
    let events = FlutterEventChannel(name: "app.kumaanime/music/events", binaryMessenger: messenger)
    events.setStreamHandler(musicEvents)
    musicEventChannel = events
    let channel = FlutterMethodChannel(name: "app.kumaanime/music", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(FlutterMethodNotImplemented); return }
      let session = AVAudioSession.sharedInstance()
      let available = UIApplication.shared.applicationState == .active && !self.voiceNoteActive &&
        session.category != .record && session.mode != .voiceChat && session.mode != .videoChat
      self.musicEvents.handle(call, available: available, result: result)
    }
    musicChannel = channel
    musicNetwork.pathUpdateHandler = { [weak self] path in
      self?.musicEvents.networkChanged(path)
      self?.nchatDeviceChannel?.invokeMethod("changed", arguments: nil)
    }
    musicNetwork.start(queue: .main)
    musicInactiveObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.musicEvents.interrupt()
    }
    musicInterruptionObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification,
      object: AVAudioSession.sharedInstance(),
      queue: .main
    ) { [weak self] notification in
      guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
      if type == .began {
        if self?.voiceNoteActive == true { self?.voiceNoteChannel?.invokeMethod("lost", arguments: nil) }
        self?.musicEvents.interrupt()
      }
    }
    musicRouteObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification,
      object: AVAudioSession.sharedInstance(),
      queue: .main
    ) { [weak self] notification in
      guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
            AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
      if self?.voiceNoteActive == true { self?.voiceNoteChannel?.invokeMethod("lost", arguments: nil) }
      self?.musicEvents.interrupt(disconnected: true)
    }
  }

  // Flutter's default 200 ms storyboard fade would superimpose a second,
  // static logo on the glint. Keep the actual launch view until first raster.
  private static func continueLaunchScreen(on controller: FlutterViewController) {
    guard let launch = controller.splashScreenView else { return }
    UIView.performWithoutAnimation {
      controller.splashScreenView = nil
    }
    launch.alpha = 1
    launch.frame = controller.view.bounds
    launch.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    controller.view.addSubview(launch)
    controller.setFlutterViewDidRenderCallback { [weak launch] in
      launch?.removeFromSuperview()
    }
  }

  private static func captureNovaWorldWindow(_ controller: FlutterViewController) -> [String: Any] {
    let policy = controller.supportedInterfaceOrientations
    var orientations: [String] = []
    if policy.contains(.portrait) { orientations.append("portraitUp") }
    if policy.contains(.landscapeLeft) { orientations.append("landscapeLeft") }
    if policy.contains(.portraitUpsideDown) { orientations.append("portraitDown") }
    if policy.contains(.landscapeRight) { orientations.append("landscapeRight") }

    let statusHidden: Bool
    if #available(iOS 13.0, *) {
      statusHidden = controller.viewIfLoaded?.window?.windowScene?.statusBarManager?.isStatusBarHidden
        ?? controller.prefersStatusBarHidden
    } else {
      statusHidden = UIApplication.shared.isStatusBarHidden
    }
    let homeHidden = controller.prefersHomeIndicatorAutoHidden
    return [
      "orientations": orientations,
      "immersive": statusHidden && homeHidden,
      "top": !statusHidden,
      "bottom": !homeHidden,
    ]
  }

  deinit {
    novaWorldWindowChannel?.setMethodCallHandler(nil)
    updateChannel?.setMethodCallHandler(nil)
    musicChannel?.setMethodCallHandler(nil)
    musicEventChannel?.setStreamHandler(nil)
    musicNetwork.cancel()
    if let observer = musicInactiveObserver {
      NotificationCenter.default.removeObserver(observer)
    }
    if let observer = musicInterruptionObserver {
      NotificationCenter.default.removeObserver(observer)
    }
    if let observer = musicRouteObserver {
      NotificationCenter.default.removeObserver(observer)
    }
  }
}

// WKWebView owns the media session. Scope notifications to the active visible
// video without reconfiguring the shared audio session used by calls and clips.
final class MusicFocusEvents: NSObject, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private var network: [String: Bool]?
  private var focus: (request: Int, pauseOnDisconnect: Bool)?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    if let network = network { events(network) }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    focus = nil
    return nil
  }

  func networkChanged(_ path: NWPath) {
    let state = [
      "online": path.status == .satisfied,
      "wifi": path.usesInterfaceType(.wifi),
      "metered": path.isExpensive || path.isConstrained,
    ]
    network = state
    sink?(state)
  }

  func handle(_ call: FlutterMethodCall, available: Bool, result: FlutterResult) {
    guard call.method == "acquireFocus" || call.method == "releaseFocus" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let data = call.arguments as? [String: Any], let request = data["request"] as? Int else {
      result(FlutterError(code: "music_invalid", message: "Missing playback request", details: nil))
      return
    }
    if call.method == "releaseFocus" {
      if focus?.request == request { focus = nil }
    } else {
      guard let pause = data["pauseOnDisconnect"] as? Bool else {
        result(FlutterError(code: "music_invalid", message: "Missing headset preference", details: nil))
        return
      }
      guard available, sink != nil else {
        result(FlutterError(code: "music_focus", message: "Audio focus unavailable", details: nil))
        return
      }
      focus = (request, pause)
    }
    result(nil)
  }

  func interrupt(disconnected: Bool = false) {
    guard let active = focus, !disconnected || active.pauseOnDisconnect else { return }
    focus = nil
    sink?(["request": active.request, "youtubeCommand": disconnected ? "disconnected" : "interruptionBegan"])
  }
}
