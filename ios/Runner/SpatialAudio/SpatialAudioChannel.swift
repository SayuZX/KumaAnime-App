import AVFoundation
import Flutter
import UIKit

final class SpatialAudioChannel {
  private let channel: FlutterMethodChannel
  private let control = DispatchQueue(label: "app.kumaanime.spatial.control", qos: .userInitiated)
  private let session = AVAudioSession.sharedInstance()
  private var settings: [NSNumber] = []
  private var observers: [NSObjectProtocol] = []
  private var active: Preview?

  private struct Preview {
    let id: Int
    let source: String
    let player: NovaSpatialPreview
    let previous: SessionMode
    let engineObserver: NSObjectProtocol
  }

  private struct SessionMode {
    let category: AVAudioSession.Category
    let mode: AVAudioSession.Mode
    let policy: AVAudioSession.RouteSharingPolicy
    let options: AVAudioSession.CategoryOptions

    init(_ session: AVAudioSession) {
      category = session.category
      mode = session.mode
      policy = session.routeSharingPolicy
      options = session.categoryOptions
    }

    static func isPreview(_ session: AVAudioSession) -> Bool {
      session.category == .playback && session.mode == .default &&
        session.routeSharingPolicy == .default && session.categoryOptions.isEmpty
    }

    func restore(_ session: AVAudioSession) throws {
      guard Self.isPreview(session) else { return }
      if category != .playback || mode != .default || policy != .default || !options.isEmpty {
        try session.setCategory(category, mode: mode, policy: policy, options: options)
      }
    }
  }

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "app.kumaanime/spatial", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(FlutterMethodNotImplemented); return }
      let foreground = UIApplication.shared.applicationState == .active
      self.control.async {
        let response = self.handle(call, foreground: foreground)
        DispatchQueue.main.async { result(response) }
      }
    }
    observe(UIApplication.willResignActiveNotification) { service, _ in service.finish() }
    observe(AVAudioSession.interruptionNotification) { service, notification in
      if notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
        service.finish()
      }
    }
    for name in [AVAudioSession.mediaServicesWereLostNotification, AVAudioSession.mediaServicesWereResetNotification] {
      observe(name) { service, _ in service.finish(error: true) }
    }
    observe(AVAudioSession.routeChangeNotification) { service, notification in
      let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
      if raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue ||
          raw == AVAudioSession.RouteChangeReason.noSuitableRouteForCategory.rawValue ||
          !SessionMode.isPreview(service.session) {
        service.finish()
      }
      service.emit("changed")
    }
    observe(AVAudioSession.spatialPlaybackCapabilitiesChangedNotification) { service, _ in
      service.emit("changed")
    }
  }

  deinit {
    for observer in observers { NotificationCenter.default.removeObserver(observer) }
    stop()
    let channel = channel
    DispatchQueue.main.async { channel.setMethodCallHandler(nil) }
  }

  private func observe(_ name: Notification.Name, handler: @escaping (SpatialAudioChannel, Notification) -> Void) {
    let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
      self?.control.async { [weak self] in
        if let self = self { handler(self, note) }
      }
    }
    observers.append(token)
  }

  private func emit(_ name: String, _ arguments: [String: Any]? = nil) {
    DispatchQueue.main.async { [weak self] in self?.channel.invokeMethod(name, arguments: arguments) }
  }

  private func handle(_ call: FlutterMethodCall, foreground: Bool) -> Any? {
    switch call.method {
    case "configure":
      guard let values = call.arguments as? [NSNumber], values.count == 8,
            values.allSatisfy({ $0.floatValue.isFinite }) else { return failure("arguments") }
      settings = values
      active?.player.configure(values)
      return nil
    case "status":
      return status()
    case "play":
      guard let args = call.arguments as? [String: Any], let id = args["id"] as? Int,
            let source = args["source"] as? String, source == "demo" || source == "localAudio",
            let path = args["path"] as? String, path.hasPrefix("/"), !path.utf8.contains(0)
      else { return failure("arguments") }
      guard foreground else { return failure("focus") }
      return play(id: id, source: source, url: URL(fileURLWithPath: path))
    case "stop":
      return stop() ? nil : failure("focus")
    default:
      return FlutterMethodNotImplemented
    }
  }

  private func failure(_ code: String) -> FlutterError {
    FlutterError(code: code, message: nil, details: nil)
  }

  private func play(id: Int, source: String, url: URL) -> FlutterError? {
    guard stop() else { return failure("focus") }
    guard let player = NovaSpatialPreview(url: url) else { return failure("playback") }
    let previous = SessionMode(session)
    guard previous.category != .record, previous.category != .playAndRecord,
          previous.mode != .voiceChat, previous.mode != .videoChat else { return failure("focus") }
    do {
      try session.setCategory(.playback, mode: .default, policy: .default, options: [])
      try session.setActive(true)
    } catch {
      try? previous.restore(session)
      return failure("focus")
    }

    // A late callback from a stopped graph must never finish its replacement.
    let finished = { [weak self, weak player] () -> Void in
      self?.control.async { [weak self, weak player] in
        guard let player = player, self?.active?.player === player else { return }
        self?.finish(error: player.inputLost)
      }
    }
    guard player.start(settings: settings, completion: finished), let engine = player.engine else {
      player.stop()
      releaseSession(previous)
      return failure("playback")
    }
    // Never release the graph on AVFAudio's configuration or completion queue.
    let token = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                        object: engine, queue: nil) { _ in finished() }
    active = Preview(id: id, source: source, player: player, previous: previous, engineObserver: token)
    return nil
  }

  @discardableResult
  private func releaseSession(_ previous: SessionMode) -> Bool {
    guard SessionMode.isPreview(session) else { return true }
    do {
      try session.setActive(false, options: .notifyOthersOnDeactivation)
      try previous.restore(session)
      return true
    } catch {
      NSLog("Nova preview audio session release: %@", error.localizedDescription)
      return false
    }
  }

  @discardableResult
  private func stop() -> Bool {
    guard let preview = active else { return true }
    active = nil
    NotificationCenter.default.removeObserver(preview.engineObserver)
    preview.player.stop()
    return releaseSession(preview.previous)
  }

  private func finish(error: Bool = false) {
    guard let id = active?.id else { return }
    let released = stop()
    emit("ended", ["id": id, "error": error || !released])
  }

  private func status() -> [String: Any] {
    if let player = active?.player, player.inputLost || !player.playing {
      finish(error: player.inputLost)
    }
    let player = active?.player
    let output = session.currentRoute.outputs.first
    let route: String
    switch output?.portType {
    case .builtInSpeaker: route = "speaker"
    case .headphones, .lineOut: route = "wired"
    case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE: route = "bluetooth"
    case .usbAudio: route = "usb"
    case .HDMI: route = "hdmi"
    default: route = "unknown"
    }
    return [
      "available": true, "source": active?.source ?? "none", "playing": player?.playing ?? false,
      "processing": player?.processing ?? false, "unsupported": player?.unsupported ?? false,
      "failed": player?.failed ?? false, "underruns": player?.underruns ?? 0,
      "device": output?.portName ?? "", "route": route, "systemSpatial": output?.isSpatialAudioEnabled ?? false,
      "rate": player?.rate ?? 0, "channels": player?.channels ?? 0,
    ]
  }
}
