import UIKit
import Flutter
import class background_downloader.BDPlugin
import AVFoundation
import Network
import BackgroundTasks
import FirebaseAuth
import FirebaseCore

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
  private var togetherMedia: TogetherMedia?
  private var voiceNoteActive = false
  private var nchatLocation: NChatLocation?
  private let musicNetwork = NWPathMonitor()
  private var spatialAudio: SpatialAudioChannel?
  private let launcherIcons = LauncherIcons()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if FirebaseApp.app() == nil, Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
      FirebaseApp.configure()
    }
    GeneratedPluginRegistrant.register(with: self)
    launcherIcons.registerBackgroundRefresh()
    if let controller = window?.rootViewController as? FlutterViewController {
      launcherIcons.connect(to: controller.binaryMessenger)
      AppDelegate.continueLaunchScreen(on: controller)
      configureUpdates(on: controller)
      configureVoiceNotes(on: controller)
      togetherMedia = TogetherMedia(controller: controller)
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
@MainActor
private final class LauncherIcons: NSObject {
  private enum Key {
    static let owner = "nova.icon.owner"
    static let expiring = "nova.icon.pendingExpiryReset"
    static let restored = "nova.icon.restored"
    static func cache(_ uid: String) -> String { "nova.icon.access.\(uid)" }
  }

  private enum Failure: String, Error {
    case invalid = "invalid_icon", denied = "subscription_required", offline = "entitlement_unavailable"
    case failed = "icon_change_failed", busy, unsupported
  }

  private let defaults = UserDefaults.standard
  private let identifier = Bundle.main.bundleIdentifier! + ".launcher-icon"
  private let alternates: Set<String> = {
    let info = Bundle.main.infoDictionary
    let ipad = UIDevice.current.userInterfaceIdiom == .pad ? info?["CFBundleIcons~ipad"] : nil
    let icons = (ipad ?? info?["CFBundleIcons"]) as? [String: Any]
    let names = icons?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]
    return Set(names.keys.filter { $0.hasPrefix("nova_premium_") })
  }()
  private var channel: FlutterMethodChannel?
  private var applying = false
  private var writing: Task<Void, Error>?
  private var refresh: (uid: String, task: Task<IconAccess, Never>)?
  private var generation = 0
  private var scheduled: Date?
  private var backgroundTask: BGTask?

  private var owner: String? { defaults.string(forKey: Key.owner) }
  private var selection: String { UIApplication.shared.alternateIconName ?? "default" }
  private var user: User? {
    guard let app = FirebaseApp.app(), let current = Auth.auth(app: app).currentUser,
          !current.isAnonymous else { return nil }
    return current
  }

  func registerBackgroundRefresh() {
    BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
      Task { @MainActor in
        guard let self else { task.setTaskCompleted(success: false); return }
        self.runBackground(task)
      }
    }
    NotificationCenter.default.addObserver(self, selector: #selector(onActive(_:)),
      name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  func connect(to messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "kumaanime.app/launcher_icon", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      Task { @MainActor in
        guard let self else { result(FlutterMethodNotImplemented); return }
        do {
          let args = call.arguments as? [String: Any]
          let uid = args?["uid"] as? String
          switch call.method {
          case "getSelection":
            try await self.reconcile(self.user?.uid)
            result(self.selection)
          case "reconcileLocal":
            let current = self.user?.uid
            if uid == nil || uid != current || (self.refresh != nil && self.refresh?.uid != current) {
              self.invalidate()
            }
            try await self.reconcile(uid == current ? uid : nil)
            result(self.selection)
          case "getAccess":
            if UIApplication.shared.applicationState == .active && !UIApplication.shared.supportsAlternateIcons {
              throw Failure.unsupported
            }
            let access = try await self.sync()
            let restored = self.defaults.string(forKey: Key.restored)
            if restored != nil { self.defaults.removeObject(forKey: Key.restored) }
            result([
              "active": access.active,
              "expiresAt": access.expiresAt as Any? ?? NSNull(),
              "unavailable": access.unavailable,
              "restored": restored != nil && restored == self.user?.uid,
            ] as [String: Any])
          case "applyIcon":
            guard let name = args?["id"] as? String else { throw Failure.invalid }
            try await self.apply(name, uid: uid)
            result(self.selection)
          default: result(FlutterMethodNotImplemented)
          }
        } catch {
          result(FlutterError(code: ((error as? Failure) ?? .failed).rawValue,
                              message: nil, details: nil))
        }
      }
    }
  }

  private func apply(_ name: String, uid: String?) async throws {
    guard UIApplication.shared.supportsAlternateIcons else { throw Failure.unsupported }
    guard name == "default" || alternates.contains(name) else { throw Failure.invalid }
    guard UIApplication.shared.applicationState == .active, !applying, writing == nil else { throw Failure.busy }
    applying = true
    defer { applying = false }
    if name == "default" {
      try await change(to: nil, owner: nil)
      return
    }
    guard let uid, user?.uid == uid else { throw Failure.denied }
    let revision = generation
    let access = try await sync()
    guard revision == generation, user?.uid == uid else { throw Failure.denied }
    guard access.active else { throw access.unavailable ? Failure.offline : Failure.denied }
    try await change(to: name, owner: uid, revision: revision)
    guard revision == generation, user?.uid == uid, cached(uid)?.active == true else {
      try await reconcile(revision == generation ? user?.uid : nil)
      throw Failure.denied
    }
    schedule(access.expiresAt)
  }

  private func change(to name: String?, owner: String?, revision: Int? = nil) async throws {
    guard writing == nil else { throw Failure.busy }
    let operation = Task { @MainActor in
      defer { self.writing = nil }
      if let owner, revision != self.generation || owner != self.user?.uid || self.cached(owner)?.active != true {
        throw Failure.denied
      }
      let app = UIApplication.shared
      if app.alternateIconName != name {
        guard app.supportsAlternateIcons else { throw Failure.unsupported }
        guard app.applicationState == .active else { throw Failure.busy }
        try await app.setAlternateIconName(name)
        guard app.alternateIconName == name else { throw Failure.failed }
      }
      self.defaults.set(owner, forKey: Key.owner)
      let expired = self.defaults.string(forKey: Key.expiring)
      self.defaults.set(name == nil ? expired : nil, forKey: Key.restored)
      self.defaults.removeObject(forKey: Key.expiring)
      if name == nil { self.cancelSchedule() }
    }
    writing = operation
    try await operation.value
  }

  private func cached(_ uid: String) -> IconAccess? {
    guard let data = defaults.data(forKey: Key.cache(uid)) else { return nil }
    return try? JSONDecoder().decode(IconAccess.self, from: data)
  }

  private func invalidate() {
    generation += 1
    refresh?.task.cancel()
    refresh = nil
  }

  private func sync() async throws -> IconAccess {
    guard let account = user else {
      invalidate()
      try await reconcile(nil)
      return .denied
    }
    let uid = account.uid
    if let pending = refresh, pending.uid != uid { invalidate() }
    if let owner, owner != uid { try await reconcile(uid) }
    guard user?.uid == uid else { throw Failure.denied }
    let revision = generation
    let task: Task<IconAccess, Never>
    if let pending = refresh {
      task = pending.task
    } else {
      task = Task { await IconLedger.verify(account) }
      refresh = (uid, task)
    }
    var access = await task.value
    try Task.checkCancellation()
    guard generation == revision, user?.uid == uid else {
      if generation == revision { invalidate() }
      try await reconcile(user?.uid)
      throw Failure.denied
    }
    if refresh?.task == task { refresh = nil }
    if access.unavailable {
      if let local = cached(uid) {
        if local.active {
          access = local
        } else {
          defaults.removeObject(forKey: Key.cache(uid))
        }
      }
    } else if access.active {
      defaults.set(try JSONEncoder().encode(access), forKey: Key.cache(uid))
    } else {
      defaults.removeObject(forKey: Key.cache(uid))
    }
    try await reconcile(uid)
    guard generation == revision, user?.uid == uid else { throw Failure.denied }
    return access.active || access.unavailable ? access : .denied
  }

  private func reconcile(_ uid: String?) async throws {
    if let writing { _ = await writing.result }
    guard let name = UIApplication.shared.alternateIconName else {
      if owner != nil || defaults.string(forKey: Key.expiring) != nil {
        try await change(to: nil, owner: nil)
      }
      return
    }
    if let uid, uid == user?.uid, uid == owner, alternates.contains(name) {
      if let access = cached(uid), access.active {
        schedule(access.expiresAt)
        return
      }
      defaults.removeObject(forKey: Key.cache(uid))
      defaults.set(uid, forKey: Key.expiring)
    }
    // UIKit only changes icons while active. Removing ownership makes the reset
    // durable even if the subscription renews before the next foreground launch.
    defaults.removeObject(forKey: Key.owner)
    cancelSchedule()
    if UIApplication.shared.applicationState == .active {
      try await change(to: nil, owner: nil)
    }
  }

  @objc private func onActive(_ notification: Notification) {
    guard selection != "default" else { return }
    Task {
      if let owner, owner == user?.uid, cached(owner)?.active != true {
        _ = try? await sync()
      } else {
        try? await reconcile(user?.uid)
      }
    }
  }

  private func schedule(_ expiresAt: Int64?) {
    let periodic = Date(timeIntervalSinceNow: 12 * 3600)
    let next = expiresAt.map { min(periodic, Date(timeIntervalSince1970: Double($0) / 1000)) } ?? periodic
    if let scheduled, scheduled <= next, scheduled > Date() { return }
    let request = BGAppRefreshTaskRequest(identifier: identifier)
    request.earliestBeginDate = next
    do {
      try BGTaskScheduler.shared.submit(request)
      scheduled = next
    } catch {
      // Background App Refresh can be disabled; the foreground hook still runs.
      scheduled = nil
    }
  }

  private func cancelSchedule() {
    scheduled = nil
    BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
  }

  private func runBackground(_ task: BGTask) {
    scheduled = nil
    guard owner != nil else { task.setTaskCompleted(success: true); return }
    schedule(nil)
    guard UIApplication.shared.isProtectedDataAvailable || user != nil else {
      task.setTaskCompleted(success: false)
      return
    }
    backgroundTask = task
    let work = Task { @MainActor in
      let access = try? await self.sync()
      self.finishBackground(task, success: access?.unavailable == false)
    }
    task.expirationHandler = { [weak self] in
      Task { @MainActor in
        guard let self, self.backgroundTask === task else { return }
        work.cancel()
        if UIApplication.shared.applicationState == .background { self.invalidate() }
        self.finishBackground(task, success: false)
      }
    }
  }

  private func finishBackground(_ task: BGTask, success: Bool) {
    guard backgroundTask === task else { return }
    backgroundTask = nil
    task.expirationHandler = nil
    task.setTaskCompleted(success: success)
  }
}

private struct IconAccess: Codable {
  let verifiedAt: Int64?
  let expiresAt: Int64?
  let unavailable: Bool
  static let denied = IconAccess(verifiedAt: nil, expiresAt: nil, unavailable: false)
  static let offline = IconAccess(verifiedAt: nil, expiresAt: nil, unavailable: true)
  static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
  var active: Bool {
    guard let verifiedAt else { return false }
    let now = Self.now
    return now >= verifiedAt && (expiresAt.map { now < $0 } ?? true)
  }
}

private enum IconLedger {
  private struct Entitlement: Decodable {
    let active: Bool
    let activeUntil: Int64?
    let lifetime: Bool

    enum Field: CodingKey { case active, activeUntil, lifetime, serverTimeMs }

    init(from decoder: Decoder) throws {
      let data = try decoder.container(keyedBy: Field.self)
      active = try data.decode(Bool.self, forKey: .active)
      lifetime = try data.decode(Bool.self, forKey: .lifetime)
      activeUntil = try data.decode(Int64?.self, forKey: .activeUntil)
    }

    func verified(at server: Int64) -> IconAccess {
      let range: Range<Int64> = 1_000_000_000_000..<253_402_300_800_000
      guard active, range.contains(server), lifetime == (activeUntil == nil) else { return .denied }
      if let until = activeUntil, until <= server || !range.contains(until) { return .denied }
      let now = IconAccess.now
      return IconAccess(verifiedAt: now, expiresAt: activeUntil.map { now + ($0 - server) }, unavailable: false)
    }
  }

  private struct Sync: Decodable {
    let uid: String
    let active: Bool
    let tierId: String
    let access: IconAccess?
    private enum Field: CodingKey { case uid, active, tierId }

    init(from decoder: Decoder) throws {
      let data = try decoder.container(keyedBy: Field.self)
      uid = try data.decode(String.self, forKey: .uid)
      active = try data.decode(Bool.self, forKey: .active)
      tierId = try data.decode(String.self, forKey: .tierId)
      let times = try decoder.container(keyedBy: Entitlement.Field.self)
      if times.contains(.serverTimeMs) || times.contains(.lifetime) || times.contains(.activeUntil) {
        let server = try times.decode(Int64.self, forKey: .serverTimeMs)
        access = try Entitlement(from: decoder).verified(at: server)
      } else {
        access = nil
      }
    }
  }

  private struct State: Decodable {
    let entitlement: Entitlement
    let serverTimeMs: Int64
  }
  private enum RequestError: Error { case denied, unavailable }
  private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
      completionHandler(nil)
    }
  }
  private static let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
  private static let origin: URL? = {
    guard let file = Bundle.main.url(forResource: "NovaAPIBaseURL", withExtension: "txt"),
          let value = try? String(contentsOf: file, encoding: .utf8),
          let url = URL(string: value), url.scheme == "https", url.host?.isEmpty == false,
          url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
          !value.contains("\\"), !value.contains(where: { $0.isWhitespace }) else { return nil }
    return url
  }()

  private static func post<T: Decodable>(_ method: String, token: String) async throws -> T {
    try Task.checkCancellation()
    guard let origin else { throw RequestError.unavailable }
    var request = URLRequest(url: origin.appendingPathComponent(method), cachePolicy: .reloadIgnoringLocalCacheData,
                             timeoutInterval: 10)
    request.httpMethod = "POST"
    request.httpBody = Data("{}".utf8)
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw RequestError.unavailable }
    if http.statusCode == 401 || http.statusCode == 403 { throw RequestError.denied }
    guard http.statusCode == 200 else { throw RequestError.unavailable }
    return try JSONDecoder().decode(T.self, from: data)
  }

  static func verify(_ user: User) async -> IconAccess {
    do {
      let token = try await user.getIDToken()
      guard !token.isEmpty, let app = FirebaseApp.app(),
            Auth.auth(app: app).currentUser?.uid == user.uid else { return .denied }
      let sync: Sync = try await post("subscriptionSyncAccess", token: token)
      guard sync.uid == user.uid, sync.active, !sync.tierId.isEmpty else { return .denied }
      if let access = sync.access { return access }
      let state: State = try await post("subscriptionGetState", token: token)
      return state.entitlement.verified(at: state.serverTimeMs)
    } catch RequestError.denied, is DecodingError {
      return .denied
    } catch {
      switch (error as NSError).code {
      case AuthErrorCode.userNotFound.rawValue, AuthErrorCode.userDisabled.rawValue,
           AuthErrorCode.invalidUserToken.rawValue, AuthErrorCode.userTokenExpired.rawValue:
        return .denied
      default: return .offline
      }
    }
  }
}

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
