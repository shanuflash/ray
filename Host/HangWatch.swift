import Foundation
import QuartzCore

/// Test builds only: how long the main thread stays busy without coming back to wait for events. Each stretch over
/// 100 ms is a hang a user would feel; the state log reports how many, the longest and the last few, with the test
/// command that ran last, so long-session checks can fail on them.
enum HangWatch {
  static let threshold: CFTimeInterval = 0.1
  private(set) static var count = 0
  private(set) static var longest: CFTimeInterval = 0
  private(set) static var recent: [(ms: Int, after: String)] = []
  /// The last test command, so a hang can be traced to what caused it.
  static var lastCommand = ""
  private static var busySince: CFTimeInterval?
  private static var observer: CFRunLoopObserver?

  static func start() {
    guard TestEnvironment.isTestBuild, observer == nil else { return }
    let activities = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
    observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, 0) { _, activity in
      let now = CACurrentMediaTime()
      if activity == .afterWaiting {
        busySince = now
      } else if let since = busySince {
        busySince = nil
        note(now - since)
      }
    }
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
  }

  private static func note(_ busy: CFTimeInterval) {
    guard busy > threshold else { return }
    count += 1
    longest = max(longest, busy)
    recent.append((Int(busy * 1000), lastCommand))
    if recent.count > 8 { recent.removeFirst(recent.count - 8) }
  }

  static func reset() {
    count = 0
    longest = 0
    recent = []
  }

  static var debug: [String: Any] {
    ["count": count, "longestMs": Int(longest * 1000), "recent": recent.map { ["ms": $0.ms, "after": $0.after] }]
  }
}
