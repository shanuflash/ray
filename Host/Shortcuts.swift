import AppKit

enum Shortcuts {
  /// Whether a key press is one of Chrome's reserved commands (New Tab, Close Tab, New Window, Quit, Settings, …) as
  /// their keys are now: Ray's menu takes it before the page. Follows Settings › Shortcuts (`MenuShortcuts.isReserved`).
  static func isReserved(_ event: NSEvent) -> Bool {
    guard event.type == .keyDown else { return false }
    return MenuShortcuts.isReserved(event)
  }
}
