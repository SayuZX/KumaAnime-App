import Flutter
import Foundation
import Network
import Photos

// PhotoManager returns a PHAsset by fetching it after saving. An add-only
// grant permits creation, but not that second read. Return creation status only.
private func saveNChatMedia(_ arguments: Any?, result: @escaping FlutterResult) {
  guard PHPhotoLibrary.authorizationStatus(for: .addOnly) == .authorized,
        let args = arguments as? [String: Any],
        let path = args["path"] as? String,
        let video = args["video"] as? Bool else {
    result(FlutterError(code: "photo_access", message: nil, details: nil))
    return
  }
  let file = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
  let manager = FileManager.default
  let caches = manager.urls(for: .cachesDirectory, in: .userDomainMask)
  let support = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
  let roots = caches.flatMap { root in
    ["nchat-downloads-v1", "nchat-support-guest-v1"].map { root.appendingPathComponent($0) }
  } + support.map { $0.appendingPathComponent("nchat-media-v1") }
  guard roots.contains(where: { file.path.hasPrefix($0.resolvingSymlinksInPath().path + "/") }),
        (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
    result(FlutterError(code: "invalid_media", message: nil, details: nil))
    return
  }
  PHPhotoLibrary.shared().performChanges({
    let creation = PHAssetCreationRequest.forAsset()
    creation.addResource(with: video ? .video : .photo, fileURL: file, options: nil)
  }) { saved, _ in
    DispatchQueue.main.async {
      if saved { result(nil) }
      else { result(FlutterError(code: "photo_save", message: nil, details: nil)) }
    }
  }
}

func configureNChatDevice(on controller: FlutterViewController, monitor: NWPathMonitor) -> FlutterMethodChannel {
  NChatVideoExport.register(controller.binaryMessenger)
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
    case "saveMedia":
      saveNChatMedia(call.arguments, result: result)
    case "privateOutbox":
      do {
        let manager = FileManager.default
        let support = try manager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                      appropriateFor: nil, create: true)
        var folder = support.appendingPathComponent("nchat_outbox_once", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let flags = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard flags.isDirectory == true, flags.isSymbolicLink != true else {
          result(FlutterError(code: "storage", message: nil, details: nil))
          return
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        result(nil)
      } catch {
        result(FlutterError(code: "storage", message: error.localizedDescription, details: nil))
      }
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
