import Flutter
import UIKit
import UserNotifications

/// Installed before Firebase claims the center. Firebase and Awesome both
/// forward unhandled responses to the delegate they replaced; this is the
/// terminal delegate and must not call either plugin a second time.
final class NChatNotifications: NSObject, UNUserNotificationCenterDelegate {
  private let channel: FlutterMethodChannel
  private let center = UNUserNotificationCenter.current()
  private var pending: [([String: String], () -> Void)] = []
  private var ready = false

  init(controller: FlutterViewController) {
    channel = FlutterMethodChannel(name: "app.kumaanime/nchat/notifications", binaryMessenger: controller.binaryMessenger)
    super.init()
    center.delegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(FlutterMethodNotImplemented); return }
      switch call.method {
      case "configure":
        guard let labels = call.arguments as? [String: String] else { result(FlutterMethodNotImplemented); return }
        self.configure(labels)
        result(nil)
      case "clear":
        guard let query = call.arguments as? [String: Any] else { result(FlutterMethodNotImplemented); return }
        self.clear(query, result: result)
      case "message":
        guard let data = call.arguments as? [String: String] else { result(FlutterMethodNotImplemented); return }
        self.present(data, result: result)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func configure(_ labels: [String: String]) {
    guard let reply = labels["reply"], let send = labels["send"], let read = labels["read"],
          let accept = labels["accept"], let decline = labels["decline"] else { return }
    let message = UNNotificationCategory(identifier: "NCHAT_MESSAGE", actions: [
      UNTextInputNotificationAction(identifier: "NCHAT_REPLY", title: reply, options: [.authenticationRequired],
                                    textInputButtonTitle: send, textInputPlaceholder: reply),
      UNNotificationAction(identifier: "NCHAT_READ", title: read, options: [.authenticationRequired])
    ], intentIdentifiers: [], options: [])
    let call = UNNotificationCategory(identifier: "NCHAT_CALL", actions: [
      UNNotificationAction(identifier: "CALL_ACCEPT", title: accept, options: [.foreground, .authenticationRequired]),
      UNNotificationAction(identifier: "CALL_DECLINE", title: decline, options: [.destructive])
    ], intentIdentifiers: [], options: [])
    center.getNotificationCategories { [center] existing in
      var categories = existing.filter { ![message.identifier, call.identifier].contains($0.identifier) }
      categories.insert(message)
      categories.insert(call)
      center.setNotificationCategories(categories)
    }
    center.getDeliveredNotifications { [center] alerts in
      let now = Int64(Date().timeIntervalSince1970 * 1000)
      let stale = alerts.compactMap { alert -> String? in
        let data = alert.request.content.userInfo
        guard data["kind"] as? String == "call", let value = data["expiresAt"] as? String,
              let expiration = Int64(value), expiration <= now else { return nil }
        return alert.request.identifier
      }
      center.removeDeliveredNotifications(withIdentifiers: stale)
    }
    ready = true
    for (data, completion) in pending { dispatch(data, completion) }
    pending.removeAll()
  }

  private func clear(_ query: [String: Any], result: @escaping FlutterResult) {
    center.getDeliveredNotifications { [center] alerts in
      let matching = alerts.compactMap { alert -> String? in
        let data = alert.request.content.userInfo
        if let call = query["callId"] as? String {
          return data["callId"] as? String == call ? alert.request.identifier : nil
        }
        guard let room = query["conversationId"] as? String, data["conversationId"] as? String == room,
              let owner = query["recipientUid"] as? String, data["recipientUid"] as? String == owner else { return nil }
        if let through = query["through"] as? NSNumber, let value = data["createdAt"] as? String,
           let created = Int64(value), created > through.int64Value { return nil }
        return alert.request.identifier
      }
      center.removeDeliveredNotifications(withIdentifiers: matching)
      DispatchQueue.main.async { result(nil) }
    }
  }

  private func present(_ data: [String: String], result: @escaping FlutterResult) {
    let content = UNMutableNotificationContent()
    content.title = data["title"] ?? "NChat"
    content.body = data["body"] ?? ""
    content.threadIdentifier = NChatCommunication.thread(data)
    if data["sound"] != "false" { content.sound = .default }
    if data["protected"] != "true" { content.categoryIdentifier = "NCHAT_MESSAGE" }
    content.userInfo = data.merging(["nchatLocal": "true"]) { _, new in new }
    let id = content.threadIdentifier + (data["updateId"] ?? data["messageId"] ?? "")
    NChatCommunication.render(content, data: data) { [center] updated in
      center.add(UNNotificationRequest(identifier: id, content: updated, trigger: nil)) { error in
        DispatchQueue.main.async {
          if let error = error {
            result(FlutterError(code: "notification_failed", message: error.localizedDescription, details: nil))
          } else { result(nil) }
        }
      }
    }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                              withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
    if notification.request.identifier == "groupNotification:nova-updates" {
      completion([.list])
      return
    }
    // Firebase delivers onMessage. Flutter checks the active room, account and
    // privacy policy first, then requests a local presentation when appropriate.
    let local = notification.request.content.userInfo["nchatLocal"] as? String == "true"
    completion(local ? [.banner, .list, .sound] : [])
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                              withCompletionHandler completion: @escaping () -> Void) {
    if response.notification.request.identifier == "groupNotification:nova-updates" {
      // Route only the downloader's local actions through its registered lifecycle delegate.
      DispatchQueue.main.async {
        let delegate = UIApplication.shared.delegate as? UNUserNotificationCenterDelegate
        if delegate?.userNotificationCenter?(center, didReceive: response, withCompletionHandler: completion) == nil {
          completion()
        }
      }
      return
    }
    let info = response.notification.request.content.userInfo
    guard info["recipientUid"] != nil && info["kind"] != nil else {
      completion()
      return
    }
    var data = [String: String]()
    for case let (key as String, value as String) in info { data[key] = value }
    data["action"] = response.actionIdentifier == UNNotificationDefaultActionIdentifier ? "" : response.actionIdentifier
    data["text"] = (response as? UNTextInputNotificationResponse)?.userText ?? ""
    DispatchQueue.main.async { self.dispatch(data, completion) }
  }

  private func dispatch(_ data: [String: String], _ completion: @escaping () -> Void) {
    guard ready else { pending.append((data, completion)); return }
    channel.invokeMethod("action", arguments: data) { _ in completion() }
  }
}
