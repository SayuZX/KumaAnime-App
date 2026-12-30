import Flutter
import XCTest
@testable import Runner

final class RunnerTests: XCTestCase {
  private let events = MusicFocusEvents()
  private var interruptions: [(Int, String)] = []

  private func listen() {
    XCTAssertNil(events.onListen(withArguments: nil) { [weak self] value in
      guard let data = value as? [String: Any], let request = data["request"] as? Int,
            let reason = data["youtubeCommand"] as? String else { return }
      self?.interruptions.append((request, reason))
    })
  }

  private func send(_ method: String, _ request: Int, pause: Bool = true,
                    available: Bool = true, expectedError: String? = nil) {
    let call = FlutterMethodCall(methodName: method, arguments: [
      "request": request, "pauseOnDisconnect": pause,
    ])
    var replied = false
    events.handle(call, available: available) { value in
      replied = true
      if let code = expectedError {
        XCTAssertEqual((value as? FlutterError)?.code, code)
      } else {
        XCTAssertNil(value)
      }
    }
    XCTAssertTrue(replied)
  }

  func testLateReleaseCannotSilenceInterruptionsForTheNextVideo() {
    listen()
    send("acquireFocus", 21)
    send("acquireFocus", 22)
    send("releaseFocus", 21)
    events.interrupt(disconnected: true)
    events.interrupt()
    XCTAssertEqual(interruptions.map { $0.0 }, [22])
    XCTAssertEqual(interruptions.map { $0.1 }, ["disconnected"])
  }

  func testHeadsetPreferenceDoesNotSuppressCallsOrBackgrounding() {
    listen()
    send("acquireFocus", 4, pause: false)
    events.interrupt(disconnected: true)
    events.interrupt()
    XCTAssertEqual(interruptions.map { $0.1 }, ["interruptionBegan"])
  }

  func testDeniedReleasedAndDetachedVideosDoNotReceiveInterruptions() {
    send("acquireFocus", 1, expectedError: "music_focus")
    listen()
    send("acquireFocus", 2, available: false, expectedError: "music_focus")
    events.interrupt()
    send("acquireFocus", 3)
    send("releaseFocus", 3, available: false)
    events.interrupt()
    send("acquireFocus", 4)
    XCTAssertNil(events.onCancel(withArguments: nil))
    listen()
    events.interrupt()
    XCTAssertTrue(interruptions.isEmpty)
  }
}
