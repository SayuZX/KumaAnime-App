import CoreLocation
import Flutter
import UIKit

/// iOS does not support Android-style persistent service notifications. A
/// tappable status strip stays above every route while the app is active.
final class NChatLocation: NSObject {
  private weak var controller: FlutterViewController?
  private let channel: FlutterMethodChannel
  private let geocoder = CLGeocoder()
  private var active: String?
  private var timer: Timer?
  private var indicator: UIButton?
  private var previousInset: CGFloat = 0

  init(controller: FlutterViewController) {
    self.controller = controller
    channel = FlutterMethodChannel(name: "nova/nchat/location", binaryMessenger: controller.binaryMessenger)
    super.init()
    NotificationCenter.default.addObserver(self, selector: #selector(stop),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self, let args = call.arguments as? [String: Any] else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "search": self.search(args, result)
      case "start": result(self.start(args))
      case "stop":
        if args["id"] as? String == self.active { self.stop() }
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func search(_ args: [String: Any], _ result: @escaping FlutterResult) {
    let locale = Locale(identifier: args["locale"] as? String ?? "en")
    let completion: CLGeocodeCompletionHandler = { places, error in
      if let error = error as? CLError, error.code != .geocodeFoundNoResult {
        result(FlutterError(code: "unavailable", message: nil, details: nil))
        return
      }
      let rows: [[String: Any]] = (places ?? []).compactMap { place in
        guard let point = place.location?.coordinate else { return nil }
        let address = [place.thoroughfare, place.locality, place.administrativeArea, place.country]
          .compactMap { $0 }.joined(separator: ", ")
        return ["lat": point.latitude, "lng": point.longitude, "name": place.name ?? address, "address": address]
      }
      result(rows)
    }
    geocoder.cancelGeocode()
    if let lat = args["lat"] as? Double, let lng = args["lng"] as? Double {
      geocoder.reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lng), preferredLocale: locale, completionHandler: completion)
    } else {
      geocoder.geocodeAddressString(args["query"] as? String ?? "", in: nil, preferredLocale: locale, completionHandler: completion)
    }
  }

  private func start(_ args: [String: Any]) -> Bool {
    guard let controller = controller, let id = args["id"] as? String, active == nil,
          let until = args["until"] as? NSNumber, let title = args["title"] as? String,
          let action = args["stop"] as? String, UIApplication.shared.applicationState == .active else { return false }
    let remaining = Date(timeIntervalSince1970: until.doubleValue / 1000).timeIntervalSinceNow
    guard remaining > 0 else { return false }
    active = id
    let button = UIButton(type: .system)
    button.setTitle("\(title) · \(action)", for: .normal)
    button.setTitleColor(.label, for: .normal)
    button.backgroundColor = .secondarySystemBackground
    button.titleLabel?.font = .preferredFont(forTextStyle: .headline)
    button.titleLabel?.adjustsFontSizeToFitWidth = true
    button.addTarget(self, action: #selector(stop), for: .touchUpInside)
    button.translatesAutoresizingMaskIntoConstraints = false
    previousInset = controller.additionalSafeAreaInsets.top
    controller.additionalSafeAreaInsets.top += 48
    controller.view.addSubview(button)
    NSLayoutConstraint.activate([
      button.bottomAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.topAnchor),
      button.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor),
      button.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor),
      button.heightAnchor.constraint(equalToConstant: 48),
    ])
    indicator = button
    timer = Timer.scheduledTimer(withTimeInterval: remaining, repeats: false) { [weak self] _ in self?.stop() }
    return true
  }

  @objc private func stop() {
    guard let id = active else { return }
    active = nil
    timer?.invalidate()
    timer = nil
    indicator?.removeFromSuperview()
    indicator = nil
    controller?.additionalSafeAreaInsets.top = previousInset
    channel.invokeMethod("stopped", arguments: id)
  }
}
