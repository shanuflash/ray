import AppKit

/// Settings › General's two warnings, each a panel that asks from the page's top centre with "Don't ask again" (which
/// turns its setting off); Return confirms, Escape or closing it cancels:
/// - ⌘Q, when "Warn before quitting with ⌘Q" is on. Pressing ⌘Q again quits. Only Ray › Quit Ray asks; quitting from the
///   Dock, logging out or an update's relaunch never does.
/// - Closing a window with two or more tabs to lose. Only a private window loses its tabs; the normal window's stay in
///   Sidebar.json, so it never asks.
/// And one the engine asks, always on: quitting or closing the last private window while downloads run, with Keep
/// Downloading by default; it stands in for ⌘Q's warning.
enum CloseWarnings {
  /// Two or more, as Ardia counts (`windowClose.ts`, MIN_TABS).
  static let severalTabs = 2

  private enum Kind: String {
    case quit, close, downloads
  }

  private static var showing: (kind: Kind, question: PanelQuestion, answer: (Bool, Bool) -> Void)?
  private static weak var confirmButton: PanelButton?
  private static weak var cancelButton: PanelButton?
  private static var last: [String: Any]?
  /// Set by the warning's Quit: the quit it started goes through.
  private static var quitConfirmed = false
  /// Windows whose close the warning confirmed: their next close goes through.
  private static var closeConfirmed: [ObjectIdentifier] = []

  // MARK: Quitting

  /// ⌘Q: true to quit now. With the warning on, the first ⌘Q shows it (false); its Quit button, or ⌘Q again while it
  /// shows, calls `quit`.
  static func allowsQuit(then quit: @escaping () -> Void) -> Bool {
    if quitConfirmed { return true }
    guard RaySettings.shared[.warnBeforeQuitting] else { return true }
    // Downloads running: the engine asks "Quit and cancel N downloads?" instead, so it's never asked twice.
    if downloadsRunning { return true }
    if let showing {
      // ⌘Q again quits, as the warning says.
      guard showing.kind == .quit else { return false }
      showing.answer(true, showing.question.check?.state == .on)
      return false
    }
    let title = "Quit Stingray?"
    let message = (RaySettings.shared[.onQuit] == "fresh"
      ? "Today's tabs close. Pinned tabs and favorites stay." : "Your tabs will be here when you open Stingray again.")
      + " Press ⌘Q again to quit."
    // Over the window you're in; with none open there's nothing to lose by asking app-wide.
    let controller = AppController.shared.current
    guard let controller, controller.window.isVisible, controller.window.attachedSheet == nil else {
      // No window to sit on: an app-wide alert (never in a test instance, which must not come forward).
      TestEnvironment.log("quit warning: no window to show it on (\(controller == nil ? "none" : "hidden or busy"))")
      if TestEnvironment.isTestBuild { return true }
      let alert = NSAlert()
      alert.messageText = title
      alert.informativeText = message
      alert.addButton(withTitle: "Quit")
      alert.addButton(withTitle: "Cancel")
      alert.showsSuppressionButton = true
      alert.suppressionButton?.title = "Don't ask again"
      last = ["kind": Kind.quit.rawValue, "title": title, "message": message, "answer": NSNull()]
      let confirmed = alert.runModal() == .alertFirstButtonReturn
      quitConfirmed = finish(.quit, confirmed: confirmed, suppressed: confirmed && alert.suppressionButton?.state == .on)
      return quitConfirmed
    }
    show(.quit, title: title, message: message, confirm: "Quit", on: controller) { confirmed in
      guard confirmed else { return }
      quitConfirmed = true
      DispatchQueue.main.async { quit() }
    }
    return false
  }

  static func quitCancelled() { quitConfirmed = false }

  // MARK: Closing a window

  /// The window's close button, or ⌘W with no tab: true to close now; with the warning on and two or more tabs to lose,
  /// shows it (false).
  static func allowsClose(_ controller: BrowserWindowController) -> Bool {
    let id = ObjectIdentifier(controller.window)
    if let at = closeConfirmed.firstIndex(of: id) {
      closeConfirmed.remove(at: at)
      return true
    }
    let tabs = tabsLost(closing: controller)
    guard RaySettings.shared[.warnBeforeClosingWindow], !AppController.shared.quitting, tabs >= severalTabs else { return true }
    // One warning at a time; a second close while it shows does nothing.
    guard showing == nil else { return false }
    let window = controller.window
    guard window.attachedSheet == nil else { return false }
    show(.close, title: "Close \(tabs) tabs?",
         message: "This private window's tabs, and everything they keep, are gone once it closes.",
         confirm: "Close Window", on: controller) { confirmed in
      guard confirmed else { return }
      closeConfirmed.append(id)
      DispatchQueue.main.async { window.performClose(nil) }
    }
    return false
  }

  static func tabsLost(closing controller: BrowserWindowController) -> Int {
    controller.isPrivate ? controller.state.allEntries.filter { !$0.isFolder }.count : 0
  }

  // MARK: Downloads

  static var downloadsRunning: Bool {
    AppController.shared.windows.contains { $0.downloads.items.contains { $0.active } }
  }

  /// The engine's `confirmCloseWithDownloads`: quitting (or closing the last private window) would cancel `count`
  /// downloads. Keep Downloading is the default; Return and Escape keep them.
  static func confirmDownloads(_ count: Int, quitting: Bool, on controller: BrowserWindowController,
                               then completion: @escaping (Bool) -> Void) {
    let noun = count == 1 ? "download" : "\(count) downloads"
    let title = quitting ? "Quit and cancel \(noun)?" : "Close and cancel \(noun)?"
    let confirm = quitting ? "Quit" : "Close Window"
    guard showing == nil, controller.window.isVisible, controller.window.attachedSheet == nil else {
      // No window to sit on, or another warning showing: an app-wide alert (never in a test instance).
      TestEnvironment.log("downloads warning: no window to show it on")
      if TestEnvironment.isTestBuild { completion(true); return }
      let alert = NSAlert()
      alert.messageText = title
      alert.addButton(withTitle: "Keep Downloading")
      alert.addButton(withTitle: confirm)
      last = ["kind": Kind.downloads.rawValue, "title": title, "message": "", "answer": NSNull()]
      let confirmed = alert.runModal() == .alertSecondButtonReturn
      completion(finish(.downloads, confirmed: confirmed, suppressed: false))
      return
    }
    show(.downloads, title: title, message: "", check: nil, confirm: confirm, cancel: "Keep Downloading",
         destructive: true, on: controller) { confirmed in completion(confirmed) }
  }

  // MARK: The panel

  /// The question as a panel that asks over `controller`'s page. The answer comes once, whichever way it's given.
  /// Buttons are [cancel, confirm]. `destructive`: the confirming one is red, it and Return wait (Return keeps the
  /// cancelling answer); else Return confirms.
  private static func show(_ kind: Kind, title: String, message: String, check: String? = "Don't ask again",
                           confirm: String, cancel: String = "Cancel", destructive: Bool = false,
                           on controller: BrowserWindowController, done: @escaping (Bool) -> Void) {
    var answered = false
    var close: (() -> Void)?
    let answer = { (confirmed: Bool, suppressed: Bool) in
      guard !answered else { return }
      answered = true
      showing = nil
      close?()
      done(finish(kind, confirmed: confirmed, suppressed: confirmed && suppressed))
    }
    var question: PanelQuestion!
    question = PanelQuestion(title: title, message: message, check: check,
                             answers: [(cancel, false, false), (confirm, !destructive, destructive)],
                             wait: destructive ? 0.5 : 0) { index in
      answer(index == 1, question.check?.state == .on)
    }
    showing = (kind, question, answer)
    confirmButton = question.buttons[1]
    cancelButton = question.buttons[0]
    last = ["kind": kind.rawValue, "title": title, "message": message, "answer": NSNull()]
    log()
    let handle = controller.panels.open(PanelSpec(
      name: kind == .quit ? "quitWarning" : kind == .close ? "closeWarning" : "downloadsWarning", content: question,
      anchor: controller.questionAnchor, closesOn: kind == .downloads ? [.escape] : [.escape, .windowInactive], asks: true,
      onReturn: { answer(!destructive, question.check?.state == .on) }, onClose: { answer(false, false) }))
    close = { handle.close() }
  }

  /// Records the answer, turns the setting off on "Don't ask again", and says whether to go on.
  private static func finish(_ kind: Kind, confirmed: Bool, suppressed: Bool) -> Bool {
    if suppressed, kind != .downloads {
      RaySettings.shared.set(kind == .quit ? AnySettingKey.warnBeforeQuitting : AnySettingKey.warnBeforeClosingWindow, false)
    }
    last?["answer"] = confirmed ? (suppressed ? "suppressed" : "confirmed") : "cancelled"
    log()
    return confirmed
  }

  private static func log() {
    DispatchQueue.main.async { AppController.shared.current?.logState("warning") }
  }

  // MARK: Tests

  /// Answers the warning showing now as its buttons would (`suppress`: with "Don't ask again" ticked).
  static func command(_ word: String) -> String {
    guard let showing else { return "no warning" }
    switch word {
    case "confirm": confirmButton?.performClick(nil)
    case "suppress":
      showing.question.check?.state = .on
      confirmButton?.performClick(nil)
    case "cancel": cancelButton?.performClick(nil)
    default: return "usage: warning confirm|suppress|cancel"
    }
    return "ok"
  }

  static var debug: [String: Any] {
    ["showing": showing?.kind.rawValue ?? NSNull(), "last": last ?? NSNull()]
  }
}
