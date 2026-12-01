import AppKit

/// Links and files other apps hand Ray (Mail, Slack, `open -a Ray`). Each opens as a new Today tab in the normal window,
/// the last one active, or in a Little Ray while that setting is on. Everything goes through AddressInput: links only as
/// http(s), files only from a document open (never a `file:` link) and only real local files of the declared types.
enum LinksFromApps {
  /// Opens that came in before the first window: on a launch by a link, AppKit delivers its open event after the engine
  /// has started and before it finishes launching.
  private static var pending: [String] = []
  /// The first window is open: opens go straight to a window.
  private static var started = false
  private static var appKitFinished = false
  private static var waiting: (([String]) -> Void)?
  private static var engineStartedAt: TimeInterval = 0

  /// Before the engine runs. AppKit's own handlers never reached `application(_:open:)` in Ray, even with the delegate
  /// set here, so Ray takes GetURL and Open Documents itself once willFinishLaunching has posted. Chrome's
  /// AppController, which would otherwise take them, never exists in Ray.
  static func install() {
    NotificationCenter.default.addObserver(
      forName: NSApplication.willFinishLaunchingNotification, object: nil, queue: nil
    ) { _ in
      if NSApp.delegate == nil { NSApp.delegate = AppController.shared }
      installHandlers()
    }
    NotificationCenter.default.addObserver(
      forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: nil
    ) { _ in
      appKitFinished = true
      openFirstWindow(after: "AppKit's launch")
    }
  }

  /// The engine has started: makes the first window with the links and files that launched Ray, once AppKit has
  /// delivered the launch's open event. A deadline keeps a launch whose finish never comes from waiting for good.
  static func whenLaunched(_ open: @escaping ([String]) -> Void) {
    engineStartedAt = ProcessInfo.processInfo.systemUptime
    waiting = open
    // The delegate is set again by now (engineDidStart), which may have put AppKit's handlers back.
    installHandlers()
    if appKitFinished { return openFirstWindow(after: "the engine") }
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { openFirstWindow(after: "the deadline") }
  }

  private static func openFirstWindow(after: String) {
    guard let open = waiting else { return }
    waiting = nil
    started = true
    let links = pending
    pending = []
    TestEnvironment.log(String(
      format: "launch: first window after %@, %.0f ms after the engine, %d links", after,
      (ProcessInfo.processInfo.systemUptime - engineStartedAt) * 1000, links.count))
    open(links)
  }

  private static func installHandlers() {
    let events = NSAppleEventManager.shared()
    events.setEventHandler(
      OpenEvents.shared, andSelector: #selector(OpenEvents.getURL(_:reply:)),
      forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    events.setEventHandler(
      OpenEvents.shared, andSelector: #selector(OpenEvents.openDocuments(_:reply:)),
      forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEOpenDocuments))
  }

  /// `documents`: the open is a document open (Finder, Dock icon), the one way a file gets in; a `file:` URL sent as a
  /// link is refused. `sent`: how many the event carried, counting any that weren't URLs.
  static func receive(_ urls: [URL], documents: Bool, sent: Int? = nil) {
    let accepted = urls.compactMap { url in
      url.isFileURL ? (documents ? AddressInput.document(fromOtherApp: url) : nil) : AddressInput.link(fromOtherApp: url)
    }
    // Counts only: never the URLs (CLAUDE.md, Logs).
    TestEnvironment.log("from other apps: \(sent ?? urls.count) received, \(accepted.count) accepted, "
      + (documents ? "documents" : "links") + (started ? "" : ", queued"))
    guard !accepted.isEmpty else { return }
    guard started else { return pending += accepted }
    // Little Ray setting: each link a quick look of its own. Files and the launch's links still open as Today tabs.
    if !documents, RaySettings.shared[.littleRayLinks] {
      accepted.forEach { LittleRay.open($0) }
      return
    }
    AppController.shared.openLinks(accepted)
  }
}

/// The Apple Events macOS sends for "open this link" (GetURL) and "open these files" (Open Documents).
private final class OpenEvents: NSObject {
  static let shared = OpenEvents()

  @objc func getURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
    let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue ?? ""
    LinksFromApps.receive([URL(string: text)].compactMap { $0 }, documents: false, sent: 1)
  }

  @objc func openDocuments(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
    guard let files = event.paramDescriptor(forKeyword: keyDirectObject) else { return }
    let items = files.numberOfItems > 0 ? (1...files.numberOfItems).compactMap { files.atIndex($0) } : [files]
    let urls = items.compactMap { $0.coerce(toDescriptorType: DescType(typeFileURL))?.fileURLValue }
    LinksFromApps.receive(urls, documents: true, sent: items.count)
  }
}

extension AppController {
  /// Opens AppKit hands the delegate itself rather than through Ray's handlers; the event behind them, if any, says
  /// whether they are documents.
  func application(_ application: NSApplication, open urls: [URL]) {
    let event = NSAppleEventManager.shared().currentAppleEvent
    let documents = event?.eventClass == AEEventClass(kCoreEventClass) && event?.eventID == AEEventID(kAEOpenDocuments)
    LinksFromApps.receive(urls, documents: documents)
  }

  /// Ray has no untitled documents, so AppKit never asks for a new one at launch or on a Dock click.
  func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

  /// Opens `urls` (already through AddressInput) in the normal window, brought to the front, reopened if closed; never a
  /// private window.
  func openLinks(_ urls: [String], in window: BrowserWindowController? = nil) {
    guard let controller = window ?? openMainWindow(forLinks: true) else { return }
    controller.openFromOtherApps(urls)
    noteFocused(controller)
    if !launchedInBackground {
      controller.window.makeKeyAndOrderFront(nil)
      NSApp.activate()
    }
  }
}
