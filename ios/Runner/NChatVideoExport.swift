import AVFoundation
import ImageIO
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

// video_compress 3.1.4 ignores the time range with audio and applies it
// twice without audio. Use one range on one export session instead.
final class NChatVideoExport {
  static func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "nova/nchat/video_export", binaryMessenger: messenger)
    let exporter = NChatVideoExport()
    channel.setMethodCallHandler { call, result in
      exporter.queue.async {
        switch call.method {
        case "inspect", "frame":
          let data = autoreleasepool { exporter.read(call) }
          DispatchQueue.main.async { result(data) }
        case "cancel":
          if let path = call.arguments as? String, exporter.session?.outputURL?.path == path {
            exporter.session?.cancelExport()
          }
          DispatchQueue.main.async { result(nil) }
        case "export":
          exporter.start(call.arguments, result)
        default:
          DispatchQueue.main.async { result(FlutterMethodNotImplemented) }
        }
      }
    }
  }

  private let queue = DispatchQueue(label: "nova.nchat.export", qos: .userInitiated)
  private var session: AVAssetExportSession?

  private func read(_ call: FlutterMethodCall) -> Any? {
    guard let args = call.arguments as? [String: Any], let source = args["source"] as? String else { return nil }
    let asset = AVURLAsset(url: URL(fileURLWithPath: source))
    guard let track = asset.tracks(withMediaType: .video).first else { return nil }
    if call.method == "inspect" {
      let size = track.naturalSize.applying(track.preferredTransform)
      let ms = asset.duration.seconds * 1000
      guard ms.isFinite, ms > 0, ms < Double(Int.max), size.width.isFinite, size.height.isFinite else { return nil }
      return ["width": Int(abs(size.width)), "height": Int(abs(size.height)),
              "durationMs": Int(ms.rounded()), "audio": !asset.tracks(withMediaType: .audio).isEmpty] as [String: Any]
    }
    let generator = AVAssetImageGenerator(asset: asset)
    generator.maximumSize = CGSize(width: 512, height: 512)
    generator.appliesPreferredTrackTransform = true
    let time = CMTime(value: (args["positionMicros"] as? NSNumber)?.int64Value ?? 0, timescale: 1000000)
    let data = NSMutableData()
    guard let image = try? generator.copyCGImage(at: time, actualTime: nil),
          let jpeg = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(jpeg, image, [kCGImageDestinationLossyCompressionQuality as String: 0.85] as CFDictionary)
    guard CGImageDestinationFinalize(jpeg) else { return nil }
    return FlutterStandardTypedData(bytes: data as Data)
  }

  private func start(_ arguments: Any?, _ result: @escaping FlutterResult) {
    func fail() { DispatchQueue.main.async { result(false) } }
    guard session == nil, let args = arguments as? [String: Any],
          let source = args["source"] as? String, let output = args["output"] as? String,
          let quality = args["quality"] as? String, let muted = args["muted"] as? Bool else {
      fail(); return
    }
    let url = URL(fileURLWithPath: output)
    let manager = FileManager.default
    let roots = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask) +
      manager.urls(for: .cachesDirectory, in: .userDomainMask) + [manager.temporaryDirectory]
    guard url.lastPathComponent == "video.mp4", !manager.fileExists(atPath: output),
          roots.contains(where: { url.deletingLastPathComponent().resolvingSymlinksInPath().path
            .hasPrefix($0.resolvingSymlinksInPath().path + "/") }) else { fail(); return }
    let asset = AVURLAsset(url: URL(fileURLWithPath: source))
    guard let track = asset.tracks(withMediaType: .video).first else { fail(); return }
    let start = CMTime(value: (args["startMs"] as? NSNumber)?.int64Value ?? 0, timescale: 1000)
    let end = (args["endMs"] as? NSNumber).map { CMTime(value: $0.int64Value, timescale: 1000) } ?? asset.duration
    guard start >= .zero, end > start, end <= asset.duration else { fail(); return }
    let range = CMTimeRange(start: start, end: end)
    let input: AVAsset
    if muted {
      let clip = AVMutableComposition()
      guard let video = clip.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
      else { fail(); return }
      video.preferredTransform = track.preferredTransform
      do { try video.insertTimeRange(range, of: track, at: .zero) }
      catch { fail(); return }
      input = clip
    } else {
      input = asset
    }
    let preset = quality == "hd" ? AVAssetExportPreset1920x1080 : AVAssetExportPreset1280x720
    guard let encoder = AVAssetExportSession(asset: input, presetName: preset),
          encoder.supportedFileTypes.contains(.mp4) else { fail(); return }
    session = encoder
    if !muted { encoder.timeRange = range }
    encoder.outputFileType = .mp4
    encoder.outputURL = url
    encoder.shouldOptimizeForNetworkUse = true
    encoder.exportAsynchronously {
      self.queue.async {
        self.session = nil
        let success = encoder.status == .completed
        if !success { try? manager.removeItem(at: url) }
        DispatchQueue.main.async { result(success) }
      }
    }
  }
}
