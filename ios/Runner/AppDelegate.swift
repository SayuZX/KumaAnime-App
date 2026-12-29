import UIKit
import Flutter
import background_downloader
import MediaPlayer
import AVFoundation
import Network

@UIApplicationMain
@objc class AppDelegate: FlutterAppDelegate {
  private var notifications: NChatNotifications?
  private var novaWorldWindowChannel: FlutterMethodChannel?
  private var updateChannel: FlutterMethodChannel?
  private var musicRemoteChannel: FlutterMethodChannel?
  private var nchatDeviceChannel: FlutterMethodChannel?
  private var musicRemoteTargets: [(MPRemoteCommand, Any)] = []
  private var musicInterruptionObserver: NSObjectProtocol?
  private var musicRouteObserver: NSObjectProtocol?
  private var nchatClipboardChannel: FlutterMethodChannel?
  private var voiceNoteChannel: FlutterMethodChannel?
  private var voiceNoteActive = false
  private var musicArtworkGeneration = 0
  private var musicArtworkKey: String?
  private var musicArtworkTask: URLSessionDataTask?
  private let musicNetwork = NWPathMonitor()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      AppDelegate.continueLaunchScreen(on: controller)
      configureUpdates(on: controller)
      configureVoiceNotes(on: controller)
      configureChatClipboard(on: controller)
      nchatDeviceChannel = configureNChatDevice(on: controller, monitor: musicNetwork)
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
      configureMusicRemote(on: controller)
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

  private func configureMusicRemote(on controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "app.kumaanime/music/remote",
      binaryMessenger: controller.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(FlutterMethodNotImplemented); return }
      switch call.method {
      case "update":
        guard let data = call.arguments as? [String: Any] else {
          result(FlutterError(code: "invalid_metadata", message: "Music metadata is missing", details: nil))
          return
        }
        self.updateMusicRemote(data)
        result(nil)
      case "clear":
        self.musicArtworkGeneration += 1
        self.musicArtworkKey = nil
        self.musicArtworkTask?.cancel()
        self.musicArtworkTask = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        self.setMusicCommandsEnabled(false)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    musicRemoteChannel = channel
    musicNetwork.pathUpdateHandler = { [weak self] path in
      self?.musicRemoteChannel?.invokeMethod("online", arguments: path.status == .satisfied)
      self?.nchatDeviceChannel?.invokeMethod("changed", arguments: nil)
    }
    musicNetwork.start(queue: .main)

    let remote = MPRemoteCommandCenter.shared()
    for (command, method) in [
      (remote.playCommand, "play"),
      (remote.pauseCommand, "pause"),
      (remote.togglePlayPauseCommand, "toggle"),
      (remote.nextTrackCommand, "next"),
      (remote.previousTrackCommand, "previous"),
      (remote.stopCommand, "stop"),
      (remote.changePlaybackPositionCommand, "seek")
    ] as [(MPRemoteCommand, String)] {
      let token = command.addTarget { [weak self] event in
        guard let channel = self?.musicRemoteChannel else { return .commandFailed }
        let position = (event as? MPChangePlaybackPositionCommandEvent)
          .map { Int(($0.positionTime * 1000).rounded()) }
        DispatchQueue.main.async {
          channel.invokeMethod(method, arguments: position)
        }
        return .success
      }
      musicRemoteTargets.append((command, token))
    }
    setMusicCommandsEnabled(false)
    musicInterruptionObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification,
      object: AVAudioSession.sharedInstance(),
      queue: .main
    ) { [weak self] notification in
      guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
      if type == .began {
        if self?.voiceNoteActive == true { self?.voiceNoteChannel?.invokeMethod("lost", arguments: nil) }
        self?.musicRemoteChannel?.invokeMethod("interruptionBegan", arguments: nil)
      } else if type == .ended {
        let flags = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        let resume = AVAudioSession.InterruptionOptions(rawValue: flags).contains(.shouldResume)
        self?.musicRemoteChannel?.invokeMethod("interruptionEnded", arguments: resume)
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
      self?.musicRemoteChannel?.invokeMethod("disconnected", arguments: nil)
    }
  }

  private func setMusicCommandsEnabled(_ enabled: Bool, canSkip: Bool = false) {
    let remote = MPRemoteCommandCenter.shared()
    remote.playCommand.isEnabled = enabled
    remote.pauseCommand.isEnabled = enabled
    remote.togglePlayPauseCommand.isEnabled = enabled
    remote.changePlaybackPositionCommand.isEnabled = enabled
    remote.stopCommand.isEnabled = enabled
    remote.nextTrackCommand.isEnabled = enabled && canSkip
    remote.previousTrackCommand.isEnabled = enabled && canSkip
  }

  private func updateMusicRemote(_ data: [String: Any]) {
    guard let id = data["id"] as? String,
          let title = data["title"] as? String,
          let artist = data["artist"] as? String else { return }
    let durationMs = (data["duration"] as? NSNumber)?.doubleValue ?? 0
    let positionMs = (data["position"] as? NSNumber)?.doubleValue ?? 0
    let playing = data["playing"] as? Bool ?? false
    let rate = (data["speed"] as? NSNumber)?.doubleValue ?? 1
    let canSkip = data["canSkip"] as? Bool ?? false
    setMusicCommandsEnabled(true, canSkip: canSkip)
    var info: [String: Any] = [
      MPNowPlayingInfoPropertyExternalContentIdentifier: id,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
      MPMediaItemPropertyTitle: title,
      MPMediaItemPropertyArtist: artist,
      MPMediaItemPropertyPlaybackDuration: durationMs / 1000,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: positionMs / 1000,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? rate : 0
    ]
    let center = MPNowPlayingInfoCenter.default()
    if let old = center.nowPlayingInfo,
       old[MPNowPlayingInfoPropertyExternalContentIdentifier] as? String == id,
       let artwork = old[MPMediaItemPropertyArtwork] {
      info[MPMediaItemPropertyArtwork] = artwork
    }
    center.nowPlayingInfo = info
    let art = data["art"] as? String ?? ""
    let key = id + "|" + art
    guard musicArtworkKey != key else { return }
    musicArtworkKey = key
    musicArtworkTask?.cancel()
    musicArtworkGeneration += 1
    let generation = musicArtworkGeneration
    guard let url = URL(string: art), url.scheme == "https" else { return }
    musicArtworkTask = URLSession.shared.dataTask(with: url) { [weak self] bytes, response, _ in
      guard let response = response as? HTTPURLResponse,
            response.statusCode == 200,
            response.mimeType?.hasPrefix("image/") == true,
            let bytes = bytes, bytes.count <= 5_000_000,
            let image = UIImage(data: bytes) else { return }
      DispatchQueue.main.async {
        guard let self = self, generation == self.musicArtworkGeneration,
              var latest = center.nowPlayingInfo,
              latest[MPNowPlayingInfoPropertyExternalContentIdentifier] as? String == id else { return }
        latest[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        center.nowPlayingInfo = latest
      }
    }
    musicArtworkTask?.resume()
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
    musicRemoteChannel?.setMethodCallHandler(nil)
    musicNetwork.cancel()
    musicArtworkTask?.cancel()
    for (command, token) in musicRemoteTargets { command.removeTarget(token) }
    if let observer = musicInterruptionObserver {
      NotificationCenter.default.removeObserver(observer)
    }
    if let observer = musicRouteObserver {
      NotificationCenter.default.removeObserver(observer)
    }
  }
}
