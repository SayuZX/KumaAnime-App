import Flutter
import Foundation
import Network

func configureNChatDevice(on controller: FlutterViewController, monitor: NWPathMonitor) -> FlutterMethodChannel {
  let backup = FlutterMethodChannel(name: "nova/nchat/backup", binaryMessenger: controller.binaryMessenger)
  backup.setMethodCallHandler { call, result in
    guard call.method == "configured" else { result(FlutterMethodNotImplemented); return }
    let info = Bundle.main.infoDictionary
    guard let client = info?["GIDClientID"] as? String,
          client.hasSuffix(".apps.googleusercontent.com"),
          let types = info?["CFBundleURLTypes"] as? [[String: Any]] else {
      result(false)
      return
    }
    let scheme = client.split(separator: ".").reversed().joined(separator: ".")
    result(types.contains { ($0["CFBundleURLSchemes"] as? [String])?.contains(scheme) == true })
  }
  let channel = FlutterMethodChannel(name: "kumaanime.app/nchat_device", binaryMessenger: controller.binaryMessenger)
  channel.setMethodCallHandler { call, result in
    switch call.method {
    case "available":
      let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityKey])
      result(values?.volumeAvailableCapacity)
    case "network":
      let path = monitor.currentPath
      guard path.status == .satisfied else { result("unknown"); return }
      if path.usesInterfaceType(.wifi) { result("wifi") }
      else if path.usesInterfaceType(.cellular) { result("cellular") }
      else { result("unknown") }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
  return channel
}
