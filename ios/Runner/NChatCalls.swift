import AVFoundation
import CallKit
import Flutter
import ReplayKit
import UIKit
import WebRTC

/// The Flutter lease owns signaling and media. CallKit holds a UUID for that
/// lease only; OS callbacks cannot mutate a replacement session.
final class NChatCalls: NSObject, CXProviderDelegate {
  private final class Session {
    let uuid = UUID()
    let id: String
    let incoming: Bool
    var group = false
    var title: String
    var video: Bool
    var connecting = false
    var connected = false
    var muted = false
    var pendingMute: Bool?
    var desiredMute = false
    var systemAnswer: CXAnswerCallAction?
    var localAnswer = false
    var foreground: FlutterResult?
    var ending = false

    init(id: String, title: String, video: Bool, incoming: Bool) {
      self.id = id
      self.title = title
      self.video = video
      self.incoming = incoming
    }

    var update: CXCallUpdate {
      let info = CXCallUpdate()
      info.localizedCallerName = title
      info.remoteHandle = CXHandle(type: .generic, value: title)
      info.hasVideo = video
      info.supportsDTMF = false
      info.supportsHolding = false
      info.supportsGrouping = false
      info.supportsUngrouping = false
      return info
    }

    func completeStart(_ started: Bool) {
      let completion = foreground
      foreground = nil
      completion?(started)
    }
  }

  private let channel: FlutterMethodChannel
  private let privacy: FlutterMethodChannel
  private weak var flutter: FlutterViewController?
  private var sensitive = false
  private var projecting = false
  private var curtain: UIView?
  private var captureMessage: String?
  private let picture: NChatCallPicture
  private let provider: CXProvider
  private let controller = CXCallController()
  private var current: Session?
  private var activated = false

  init(controller: FlutterViewController) {
    channel = FlutterMethodChannel(name: "nova/nchat/calls", binaryMessenger: controller.binaryMessenger)
    privacy = FlutterMethodChannel(name: "nova/nchat/privacy", binaryMessenger: controller.binaryMessenger)
    flutter = controller
    picture = NChatCallPicture(controller: controller)
    let configuration = CXProviderConfiguration()
    configuration.supportsVideo = true
    configuration.maximumCallGroups = 1
    configuration.maximumCallsPerCallGroup = 1
    configuration.supportedHandleTypes = [.generic]
    configuration.includesCallsInRecents = false
    provider = CXProvider(configuration: configuration)
    super.init()
    provider.setDelegate(self, queue: .main)
    picture.visibilityChanged = { [weak self] visible in
      self?.channel.invokeMethod("pip", arguments: visible)
    }
    picture.restoreCall = { [weak self] in
      guard let self = self, let session = self.current, !session.ending else { return }
      self.channel.invokeMethod("restore", arguments: session.id)
    }
    NotificationCenter.default.addObserver(self, selector: #selector(returnToRoom),
      name: UIApplication.willEnterForegroundNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(captureChanged),
      name: UIScreen.capturedDidChangeNotification, object: nil)
    privacy.setMethodCallHandler { [weak self] call, result in
      guard let self = self, call.method == "secure", let data = call.arguments as? [String: Any],
            let enabled = data["enabled"] as? Bool else {
        result(FlutterMethodNotImplemented)
        return
      }
      if enabled && (self.projecting || self.captured) {
        result(false)
        return
      }
      self.sensitive = enabled
      self.captureMessage = data["message"] as? String
      self.captureChanged()
      result(true)
    }
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(false); return }
      switch call.method {
      case "supportsPip": result(self.picture.supported); return
      case "enterPip": result(!self.sensitive && !self.projecting && self.picture.enter()); return
      case "autoPip":
        self.picture.setTexture(self.sensitive || self.projecting ? nil : call.arguments as? NSNumber)
        result(true)
        return
      default: break
      }
      guard let data = call.arguments as? [String: Any], let id = data["id"] as? String else {
        result(false)
        return
      }
      switch call.method {
      case "incoming", "foreground":
        let projection = data["projection"] as? Bool == true
        if projection && self.sensitive { result(false); return }
        self.start(id, data, ringing: call.method == "incoming") { [weak self] started in
          if started as? Bool == true {
            self?.projecting = projection
            if projection { self?.picture.stop() }
          }
          result(started)
        }
      case "update":
        guard let session = self.current, session.id == id else { result(false); return }
        self.apply(data, to: session)
        result(true)
      case "silence":
        guard let session = self.current, session.id == id, session.incoming, !session.connecting else {
          result(false)
          return
        }
        self.finish(session, reason: "silenced")
        result(true)
      case "stop":
        if self.current == nil {
          self.projecting = false
          self.picture.stop()
          self.resetRoute()
          result(true)
          return
        }
        guard let session = self.current, session.id == id else { result(false); return }
        self.finish(session, reason: data["reason"] as? String)
        result(true)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  // CallKit brings the app forward without a notification deep link. Flutter
  // restores only a minimized room; an already-visible room keeps its route.
  @objc private func returnToRoom() {
    guard let session = current, session.group, session.connected, !session.ending,
          !sensitive, !projecting else { return }
    channel.invokeMethod("restore", arguments: session.id)
  }

  private var captured: Bool {
    let screen = flutter?.viewIfLoaded?.window?.screen ?? UIScreen.main
    return screen.isCaptured || RPScreenRecorder.shared().isRecording
  }

  @objc private func captureChanged() {
    guard sensitive && captured, let window = flutter?.viewIfLoaded?.window else {
      curtain?.removeFromSuperview()
      curtain = nil
      return
    }
    // Capture can start in Control Center after the secret is already visible.
    guard curtain == nil else { return }
    let cover = UIView(frame: window.bounds)
    cover.backgroundColor = .systemBackground
    cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    cover.accessibilityViewIsModal = true
    let message = UILabel()
    message.text = captureMessage
    message.font = .preferredFont(forTextStyle: .body)
    message.adjustsFontForContentSizeCategory = true
    message.textAlignment = .center
    message.numberOfLines = 0
    message.translatesAutoresizingMaskIntoConstraints = false
    cover.addSubview(message)
    NSLayoutConstraint.activate([
      message.leadingAnchor.constraint(equalTo: cover.safeAreaLayoutGuide.leadingAnchor, constant: 24),
      message.trailingAnchor.constraint(equalTo: cover.safeAreaLayoutGuide.trailingAnchor, constant: -24),
      message.centerYAnchor.constraint(equalTo: cover.centerYAnchor)
    ])
    window.addSubview(cover)
    curtain = cover
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
    curtain?.removeFromSuperview()
    privacy.setMethodCallHandler(nil)
    picture.stop()
    channel.setMethodCallHandler(nil)
    provider.invalidate()
  }

  private func start(_ id: String, _ data: [String: Any], ringing: Bool, result: @escaping FlutterResult) {
    if let session = current {
      guard session.id == id, !session.ending else { result(false); return }
      if ringing || session.connecting {
        apply(data, to: session)
        result(true)
        return
      }
      session.foreground = result
      if let action = session.systemAnswer {
        session.systemAnswer = nil
        activate(session, action)
      } else {
        session.localAnswer = true
        request(CXAnswerCallAction(call: session.uuid), for: session)
      }
      return
    }
    // Privacy/sound policies can require an in-app-only incoming alert. Don't
    // turn such an answer into a fictitious outgoing transaction.
    if !ringing && data["incoming"] as? Bool == true {
      result(true)
      return
    }
    guard let title = data["title"] as? String else { result(false); return }
    let session = Session(id: id, title: title, video: data["video"] as? Bool == true, incoming: ringing)
    current = session
    session.desiredMute = data["muted"] as? Bool == true
    session.group = data["group"] as? Bool == true
    session.foreground = result
    if ringing {
      provider.reportNewIncomingCall(with: session.uuid, update: session.update) { [weak self] error in
        DispatchQueue.main.async {
          guard let self = self, self.current === session else { return }
          if error != nil { self.current = nil }
          session.completeStart(error == nil)
        }
      }
    } else {
      let action = CXStartCallAction(call: session.uuid, handle: CXHandle(type: .generic, value: title))
      action.isVideo = session.video
      request(action, for: session)
    }
  }

  private func request(_ action: CXCallAction, for session: Session) {
    controller.request(CXTransaction(action: action)) { [weak self] error in
      guard error != nil else { return }
      DispatchQueue.main.async {
        guard let self = self, self.current === session else { return }
        if action is CXSetMutedCallAction {
          session.pendingMute = nil
        } else {
          self.finish(session, reason: "failed")
        }
      }
    }
  }

  private func apply(_ state: [String: Any], to session: Session) {
    let title = state["title"] as? String ?? session.title
    let video = state["video"] as? Bool ?? session.video
    if title != session.title || video != session.video {
      session.title = title
      session.video = video
      provider.reportCall(with: session.uuid, updated: session.update)
    }
    if !session.connected, let milliseconds = state["connectedAt"] as? NSNumber {
      session.connected = true
      if !session.incoming {
        provider.reportOutgoingCall(with: session.uuid, connectedAt: Date(timeIntervalSince1970: milliseconds.doubleValue / 1000))
      }
    }
    if let muted = state["muted"] as? Bool {
      session.desiredMute = muted
      synchronizeMute(session)
    }
  }

  private func synchronizeMute(_ session: Session) {
    guard session.connecting, !session.ending, session.pendingMute == nil,
          session.desiredMute != session.muted else { return }
    let action = CXSetMutedCallAction(call: session.uuid, muted: session.desiredMute)
    session.pendingMute = session.desiredMute
    request(action, for: session)
  }

  private func finish(_ session: Session, reason: String?) {
    projecting = false
    picture.stop()
    current = nil
    session.systemAnswer?.fail()
    session.completeStart(false)
    if !session.ending {
      let end: CXCallEndedReason
      switch reason {
      case "missed": end = .unanswered
      case "failed", "busy": end = .failed
      case "declined" where !session.incoming: end = .declinedElsewhere
      default: end = .remoteEnded
      }
      provider.reportCall(with: session.uuid, endedAt: Date(), reason: end)
    }
    if session.connecting { resetRoute() }
    releaseAudio()
  }

  private func resetRoute() {
    let audio = AVAudioSession.sharedInstance()
    guard audio.category == .playAndRecord else { return }
    do {
      try audio.overrideOutputAudioPort(.none)
      try audio.setPreferredInput(nil)
    } catch {
      NSLog("NChat call audio route release: %@", error.localizedDescription)
    }
  }

  private func activate(_ session: Session, _ action: CXCallAction) {
    do {
      let audio = AVAudioSession.sharedInstance()
      try audio.setCategory(.playAndRecord, mode: session.video ? .videoChat : .voiceChat, options: [.allowBluetooth])
      let rtc = RTCAudioSession.sharedInstance()
      rtc.useManualAudio = true
      rtc.isAudioEnabled = false
      session.connecting = true
      action.fulfill()
      if !session.incoming {
        provider.reportCall(with: session.uuid, updated: session.update)
        provider.reportOutgoingCall(with: session.uuid, startedConnectingAt: Date())
      }
      synchronizeMute(session)
      session.completeStart(true)
    } catch {
      action.fail()
      finish(session, reason: "failed")
    }
  }

  func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
    guard let session = current, session.uuid == action.callUUID else { action.fail(); return }
    activate(session, action)
  }

  func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
    guard let session = current, session.uuid == action.callUUID else { action.fail(); return }
    if session.localAnswer {
      activate(session, action)
      return
    }
    session.systemAnswer = action
    channel.invokeMethod("answer", arguments: session.id) { [weak self] accepted in
      guard let self = self, self.current === session, session.systemAnswer === action else { return }
      if accepted as? Bool != true {
        session.systemAnswer = nil
        action.fail()
        self.finish(session, reason: "failed")
      }
    }
  }

  func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
    guard let session = current, session.uuid == action.callUUID else { action.fail(); return }
    session.ending = true
    action.fulfill()
    channel.invokeMethod("hangUp", arguments: session.id)
    session.completeStart(false)
  }

  func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
    guard let session = current, session.uuid == action.callUUID else { action.fail(); return }
    // An in-app mute transaction mirrors an already-applied WebRTC state.
    // A newer app action may have arrived before CallKit dispatched this one.
    if session.pendingMute == action.isMuted {
      session.muted = action.isMuted
      session.pendingMute = nil
      action.fulfill()
      synchronizeMute(session)
      return
    }
    session.pendingMute = action.isMuted
    channel.invokeMethod(action.isMuted ? "mute" : "unmute", arguments: session.id) { [weak self] changed in
      guard let self = self, self.current === session, changed as? Bool == true else {
        session.pendingMute = nil
        action.fail()
        return
      }
      session.muted = action.isMuted
      session.pendingMute = nil
      action.fulfill()
      self.synchronizeMute(session)
    }
  }

  func provider(_ provider: CXProvider, timedOutPerforming action: CXAction) {
    guard let session = current, let call = action as? CXCallAction, call.callUUID == session.uuid else { return }
    if action is CXSetMutedCallAction { session.pendingMute = nil; return }
    session.systemAnswer = nil
    finish(session, reason: "failed")
    channel.invokeMethod("hangUp", arguments: session.id)
  }

  func providerDidReset(_ provider: CXProvider) {
    guard let session = current else { return }
    session.ending = true
    finish(session, reason: "failed")
    channel.invokeMethod("hangUp", arguments: session.id)
  }

  func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
    guard current?.connecting == true, !activated else { return }
    activated = true
    let rtc = RTCAudioSession.sharedInstance()
    rtc.audioSessionDidActivate(audioSession)
    rtc.isAudioEnabled = true
  }

  func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
    releaseAudio()
  }

  private func releaseAudio() {
    let rtc = RTCAudioSession.sharedInstance()
    if activated {
      activated = false
      rtc.isAudioEnabled = false
      rtc.audioSessionDidDeactivate(AVAudioSession.sharedInstance())
    }
    if current == nil { rtc.useManualAudio = false }
  }
}
