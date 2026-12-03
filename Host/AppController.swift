import AppKit

final class AppController: NSObject, RayCoreEngineDelegate, NSApplicationDelegate {
  static let shared = AppController()

  private(set) var windows: [BrowserWindowController] = []
  private(set) var quitting = false
  /// Set once the launch's first normal window opened: Settings › General › When Ray quits applies to that one only.
  private var sessionStarted = false

  /// The window used last: the key window, else the one most recently shown or focused (Ray in the background has no
  /// key window, and menu commands still belong to the window you were in).
  var current: BrowserWindowController? {
    windows.first { $0.window === NSApp.keyWindow } ?? lastFocused.flatMap { last in windows.first { $0 === last } }
      ?? windows.first { $0.window === NSApp.mainWindow } ?? windows.last
  }

  private weak var lastFocused: BrowserWindowController?

  /// The page of a Little Ray or pop-up window in front: page commands (reload, back, zoom, Developer Tools) act on it,
  /// never on the main window's tab hidden behind it.
  private var frontWindowTab: RayCoreTab? {
    (LittleRay.key?.tab ?? PopupWindow.key?.tab).flatMap { $0.closed ? nil : $0 }
  }
  /// A Little Ray or pop-up is key: main-window commands that would act out of sight (find, print, view source) are off.
  private var frontWindowIsKey: Bool { LittleRay.key != nil || PopupWindow.key != nil }

  func noteFocused(_ controller: BrowserWindowController) { lastFocused = controller }

  func engineDidStart() {
    guard let engine = RayCoreEngine.shared else { return }
    HangWatch.start()
    NSLog("[ray] engine started (Chromium %@)", engine.chromiumVersion)
    if let major = engine.chromiumVersion.split(separator: ".").first {
      SearchSuggestions.userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
        + "(KHTML, like Gecko) Chrome/\(major).0.0.0 Safari/537.36"
    }
    if let script = Bundle.main.url(forResource: "page_script", withExtension: "js"),
       let source = try? String(contentsOf: script, encoding: .utf8) {
      engine.pageScript = source
    }
    NSApp.delegate = self
    SearchEngines.install()
    AppLook.start()
    AppIconSet.start()
    MainMenu.install(target: self)
    Bookmarks.shared.start()
    installReservedKeyRouting()
    TestCommands.start()
    Updater.shared.start()
    // The first window once AppKit's launch is over, so a link or file that launched Ray (its open event comes in after
    // the engine starts) opens in place of the start page, with the session behind it.
    LinksFromApps.whenLaunched { [self] links in
      let main = openMainWindow(startURL: TestEnvironment["RAY_START_URL"], forLinks: !links.isEmpty)
      if let main, !links.isEmpty { openLinks(links, in: main) }
      // A new data dir's first window welcomes you (once; never in a test instance unless a check asks).
      if OnboardingView.showsAtLaunch { main?.showOnboarding(.firstRun) }
      if let main { DefaultBrowserAsk.shared.launched(in: main) }
    }
  }

  /// The normal window, from Sidebar.json; Ray keeps one, since there's one sidebar session. `forLinks`: links from other
  /// apps are about to open in it, so a window opened for them skips its start page, as Chrome closes its New Tab page.
  @discardableResult
  func openMainWindow(startURL: String? = nil, forLinks: Bool = false) -> BrowserWindowController? {
    if let open = windows.first(where: { !$0.isPrivate }) {
      if !launchedInBackground { open.window.makeKeyAndOrderFront(nil) }
      return open
    }
    guard let engine = RayCoreEngine.shared else { return nil }
    let controller = makeWindow(profile: engine.defaultProfile)
    // When Ray quits › Start fresh: the launch begins without last time's Today tabs (closing and reopening the window
    // later isn't a quit, so ⌘N keeps them).
    let fresh = !sessionStarted && RaySettings.shared[.onQuit] == "fresh"
    sessionStarted = true
    if fresh { controller.startFresh() }
    controller.present(background: launchedInBackground)
    if !forLinks { controller.restore(startURL: startURL, fresh: fresh) }
    controller.searches.warm()
    return controller
  }

  @objc func newWindow(_ sender: Any?) { openMainWindow() }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !windows.contains(where: { $0.window.isVisible }) { openMainWindow() }
    return true
  }

  /// Chrome's reserved shortcuts (⌘W, ⌘T, ⌘N, …) go to Ray's menu before Chrome's window can take them. With a page
  /// focused the engine already asks Ray first (preHandleKeyEvent), but with no page (an empty window) Chrome's window
  /// class runs its own command. App-local, keys to Ray's own windows only; nothing global.
  private func installReservedKeyRouting() {
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      // Escape leaves a page's full screen whatever has focus, as in Chrome (the page view may not be first responder).
      if let self, let window = event.window, let controller = self.windows.first(where: { $0.window === window }),
         controller.exitPageFullscreen(on: event) {
        return nil
      }
      guard let self, Shortcuts.isReserved(event), let window = event.window,
            self.windows.contains(where: { $0.window === window }),
            NSApp.mainMenu?.performKeyEquivalent(with: event) == true else { return event }
      return nil
    }
    NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
      if !event.modifierFlags.contains(.control) { self?.windows.forEach { $0.endTabCycle() } }
      return event
    }
  }

  func engineQuitCancelled() {
    quitting = false
    CloseWarnings.quitCancelled()
    windows.forEach { $0.resumeAfterCancelledQuit() }
  }

  /// A window's close was called off after it said yes (a download question's Keep Downloading, a page's "leave
  /// site?"): it's one of Ray's windows again.
  func windowCloseCancelled(_ controller: BrowserWindowController) {
    if !windows.contains(where: { $0 === controller }) { windows.append(controller) }
  }

  func engineWillShutDown() {
    if !quitting { windows.forEach { $0.prepareForQuit() } }
    quitting = true
    RaySettings.shared.flush()
  }

  func engineWindowForNewBrowser(of profile: RayCoreProfile, type: String) -> RayCoreWindow? {
    guard type == "normal" || type == "popup" else { return nil }
    if let window = windows.first(where: { $0.profile === profile }) { return window.coreWindow }
    if !profile.offTheRecord, profile === RayCoreEngine.shared?.defaultProfile { return openMainWindow()?.coreWindow }
    // A private page opened from elsewhere (say "Open Link in Incognito Window") gets a private window of its own, never a
    // normal one.
    if profile.offTheRecord, let main = windows.first(where: { !$0.isPrivate })?.profile {
      let controller = makeWindow(profile: profile, main: main)
      controller.present(background: launchedInBackground)
      return controller.coreWindow
    }
    return current?.coreWindow
  }

  func engineIsReservedKeyEvent(_ event: NSEvent) -> Bool {
    Shortcuts.isReserved(event)
  }

  func engine(_ engine: RayCoreEngine, permissionRequest request: [String: Any], tab: RayCoreTab) {
    guard let id = request["id"] as? String else { return }
    guard let controller = windows.first(where: { $0.owns(tab) }) else {
      RayCoreEngine.resolvePermission(id, result: "dismiss", remember: false)
      return
    }
    controller.permissions.add(request, tab: tab)
  }

  func engine(_ engine: RayCoreEngine, permissionRequestDismissed requestId: String) {
    windows.forEach { $0.permissions.dismissed(requestId) }
  }

  func engine(_ engine: RayCoreEngine, extensionInstallPrompt prompt: [String: Any], profile: RayCoreProfile,
              tab: RayCoreTab?) {
    let controller = tab.flatMap { tab in windows.first { $0.owns(tab) } }
      ?? [current].compactMap { $0 }.first { $0.profile === profile } ?? windows.first { $0.profile === profile } ?? current
    guard let controller else {
      if let id = prompt["requestId"] as? String { RayCoreEngine.resolveExtensionInstallPrompt(id, accepted: false) }
      return
    }
    controller.extensions.showInstallPrompt(prompt, in: controller)
  }

  /// A .crx dropped on a page that couldn't be installed; a cancelled prompt says nothing.
  func engine(_ engine: RayCoreEngine, extensionInstallFailed message: String, tab: RayCoreTab?) {
    guard let controller = tab.flatMap({ tab in windows.first { $0.owns(tab) } }) ?? current else { return }
    controller.extensions.installFailed(message, in: controller)
  }

  func engine(_ engine: RayCoreEngine, extensionActionPopup popup: [String: Any], tab: RayCoreTab) -> Bool {
    guard let id = popup["extensionId"] as? String, let controller = windows.first(where: { $0.owns(tab) }) else {
      return false
    }
    controller.extensions.showPopup(for: id, tab: tab, anchor: controller.extensionsAnchor)
    return true
  }

  /// File › New Private Window: a window on the profile's off-the-record side. Nothing it does is saved, and its cookies
  /// and history go when the last private window closes.
  @objc func newPrivateWindow(_ sender: Any?) {
    guard let engine = RayCoreEngine.shared else { return }
    let main = current.map { $0.mainProfile } ?? engine.defaultProfile
    engine.offTheRecordProfile(for: main) { [weak self] profile, _ in
      guard let self, let profile else { return }
      let controller = self.makeWindow(profile: profile, main: main)
      controller.present(background: launchedInBackground)
      controller.restore(startURL: nil)
    }
  }

  private func makeWindow(profile: RayCoreProfile, main: RayCoreProfile? = nil) -> BrowserWindowController {
    let directory = profile.offTheRecord ? nil : (dataDirectory as NSString).deletingLastPathComponent
    let controller = BrowserWindowController(
      profile: profile, mainProfile: main ?? profile, store: SidebarStore(directory: directory))
    controller.onClose = { [weak self, weak controller] in
      guard let self, let controller else { return }
      self.windows.removeAll { $0 === controller }
    }
    windows.append(controller)
    return controller
  }

  @objc func quit(_ sender: Any?) {
    guard !quitting else { return }
    guard CloseWarnings.allowsQuit(then: { [weak self] in self?.quit(sender) }) else { return }
    quitting = true
    windows.forEach { $0.prepareForQuit() }
    RaySettings.shared.flush()
    RayCoreEngine.shared?.quit()
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    quitting = true
    windows.forEach { $0.prepareForQuit() }
    RaySettings.shared.flush()
    return .terminateNow
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

  @objc func newTab(_ sender: Any?) { current?.beginNewTab(toggles: true) }

  @objc func checkForUpdates(_ sender: Any?) { Updater.shared.checkForUpdates(sender) }

  /// The About panel: version, the Chromium engine version, and what Ray is built on.
  @objc func showAbout(_ sender: Any?) {
    let center = NSMutableParagraphStyle()
    center.alignment = .center
    center.paragraphSpacing = 6
    let body: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: center,
    ]
    let credits = NSMutableAttributedString()
    func add(_ text: String, link: String? = nil) {
      var attributes = body
      if let link, let url = URL(string: link) { attributes[.link] = url }
      credits.append(NSAttributedString(string: text, attributes: attributes))
    }
    let engine = RayCoreEngine.shared?.chromiumVersion ?? ""
    if !engine.isEmpty { add("Chromium Engine Version \(engine)\n") }
    add("Stingray is made possible by the ")
    add("Chromium", link: "https://www.chromium.org/")
    add(" open source project, ")
    add("Helium", link: "https://github.com/imputnet/helium")
    add(" and ")
    add("Ardia", link: "https://github.com/mantrakp04/ardia")
    add("'s engine, as well as other ")
    add("open source software", link: "chrome://credits")
    add(".\n")
    add("Stingray is free software under the GNU GPL v3. ")
    add("Source code", link: "https://github.com/shanuflash/stingray")
    add(".")
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    NSApp.activate()
    NSApp.orderFrontStandardAboutPanel(options: [
      .applicationVersion: "Version \(version)",
      .version: "",
      .credits: credits,
    ])
  }
  @objc func focusAddress(_ sender: Any?) { current?.focusAddress(toggles: true) }
  @objc func copyURL(_ sender: Any?) {
    if let little = LittleRay.key { return little.copyLink() }
    current?.copyURL()
  }
  @objc func openLittleRayInRay(_ sender: Any?) { LittleRay.key?.openInRay() }
  @objc func newFolder(_ sender: Any?) { current?.newFolder() }
  @objc func importFromArc(_ sender: Any?) { current?.importFromArc() }
  @objc func importFromBrowser(_ sender: Any?) {
    let window = current.flatMap { $0.isPrivate ? nil : $0 } ?? openMainWindow()
    if let window, !launchedInBackground { window.window.makeKeyAndOrderFront(nil) }
    window?.showOnboarding(.importOnly)
  }
  @objc func showDownloads(_ sender: Any?) { current?.toggleDownloads() }
  @objc func toggleToolbar(_ sender: Any?) { current?.toggleToolbar() }
  @objc func toggleFullAddress(_ sender: Any?) { current?.toggleFullAddress() }
  @objc func toggleSiteControls(_ sender: Any?) { current?.toggleSiteControls() }
  @objc func find(_ sender: Any?) { current?.showFind() }
  @objc func findNext(_ sender: Any?) { current?.findAgain(forward: true) }
  @objc func findPrevious(_ sender: Any?) { current?.findAgain(forward: false) }
  @objc func closeTab(_ sender: Any?) {
    if SettingsWindowController.shared.isKey {
      SettingsWindowController.shared.close()
    } else if let popup = PopupWindow.key {
      popup.close()
    } else if let little = LittleRay.key {
      little.close()
    } else {
      current?.closeActive()
    }
  }
  @objc func showSettings(_ sender: Any?) { SettingsWindowController.shared.show() }

  func openChromeSettings() {
    guard let controller = current ?? openMainWindow(), let url = AddressInput.url(for: "ray://settings") else { return }
    controller.openToday(url, after: controller.activeEntry, foreground: true)
    if !launchedInBackground { controller.window.makeKeyAndOrderFront(nil) }
  }
  @objc func toggleSidebar(_ sender: Any?) { current?.toggleSidebar() }
  @objc func togglePin(_ sender: Any?) { current?.togglePin() }
  @objc func backToPinned(_ sender: Any?) { current?.backToPinned() }
  @objc func clearToday(_ sender: Any?) { current?.clearToday() }
  @objc func pasteURLAsNewTab(_ sender: Any?) { current?.pasteURLAsNewTab() }
  @objc func copyURLAsMarkdown(_ sender: Any?) { current?.copyURLAsMarkdown() }
  @objc func reload(_ sender: Any?) { (frontWindowTab ?? current?.activeTab)?.userReload() }
  @objc func reloadIgnoringCache(_ sender: Any?) { (frontWindowTab ?? current?.activeTab)?.userReloadIgnoringCache() }
  @objc func goBack(_ sender: Any?) {
    if let tab = frontWindowTab { return tab.canGoBack ? tab.userGoBack() : () }
    current?.goBack()
  }
  @objc func goForward(_ sender: Any?) {
    if let tab = frontWindowTab { return tab.canGoForward ? tab.userGoForward() : () }
    current?.goForward()
  }
  @objc func toggleDevTools(_ sender: Any?) {
    guard let tab = frontWindowTab else { return current?.toggleDevTools() ?? () }
    if tab.devToolsView == nil { tab.showDevTools() } else { tab.closeDevTools() }
  }
  @objc func printPage(_ sender: Any?) { current?.runChromeCommand(.print) }
  @objc func printWithSystemDialog(_ sender: Any?) { current?.runChromeCommand(.systemPrint) }
  @objc func savePage(_ sender: Any?) { current?.runChromeCommand(.savePage) }
  @objc func viewSource(_ sender: Any?) { current?.viewSource() }
  @objc func zoomIn(_ sender: Any?) {
    if let tab = frontWindowTab { return tab.zoomStep(1) }
    _ = current?.zoomCommand("in")
  }
  @objc func zoomOut(_ sender: Any?) {
    if let tab = frontWindowTab { return tab.zoomStep(-1) }
    _ = current?.zoomCommand("out")
  }
  @objc func actualSize(_ sender: Any?) {
    if let tab = frontWindowTab {
      if let controller = current { controller.resetZoom(of: tab) } else { tab.zoomFactor = 1 }
      return
    }
    _ = current?.zoomCommand("reset")
  }
  @objc func showHistory(_ sender: Any?) { openPage("ray://history") }
  @objc func bookmarkTab(_ sender: Any?) { current?.bookmarkTab() }
  @objc func bookmarkAllTabs(_ sender: Any?) { current?.bookmarkAllTabs() }
  @objc func showBookmarks(_ sender: Any?) { (current ?? openMainWindow())?.toggleBookmarks() }
  @objc func bookmarkManager(_ sender: Any?) { openPage("ray://bookmarks") }
  @objc func clearBrowsingData(_ sender: Any?) { openPage("ray://settings/clearBrowserData") }
  @objc func taskManager(_ sender: Any?) { current?.runChromeCommand(.taskManager) }

  func openPage(_ address: String) {
    guard let controller = current ?? openMainWindow(), let url = AddressInput.url(for: address) else { return }
    controller.showPage(url)
    if !launchedInBackground { controller.window.makeKeyAndOrderFront(nil) }
  }
  @objc func nextTab(_ sender: Any?) { current?.cycleTab(by: 1) }
  @objc func previousTab(_ sender: Any?) { current?.cycleTab(by: -1) }
  // ⌃Tab and ⌃⇧Tab both land on one of these (AppKit may match the ⌃Tab item for either), so the direction comes from
  // whether ⇧ was down in the key itself.
  @objc func nextTabWithControl(_ sender: Any?) { current?.cycleTabWithControl(by: shiftIsDown ? -1 : 1) }
  @objc func previousTabWithControl(_ sender: Any?) { current?.cycleTabWithControl(by: -1) }

  private var shiftIsDown: Bool {
    guard let event = NSApp.currentEvent, event.type == .keyDown else { return false }
    return event.modifierFlags.contains(.shift)
  }
  @objc func selectTab(_ sender: NSMenuItem) { current?.selectTab(number: sender.tag) }

  private var spacesWindow: BrowserWindowController? { current.flatMap { $0.hasSpaces ? $0 : nil } }
  @objc func selectSpace(_ sender: NSMenuItem) { spacesWindow?.switchSpace(number: sender.tag) }
  @objc func nextSpace(_ sender: Any?) { spacesWindow?.cycleSpace(by: 1) }
  @objc func previousSpace(_ sender: Any?) { spacesWindow?.cycleSpace(by: -1) }
  @objc func newSpace(_ sender: Any?) { spacesWindow?.newSpace() }
  @objc func editSpace(_ sender: Any?) {
    guard let window = spacesWindow else { return }
    window.spaceAction("edit", window.state.current)
  }
  @objc func deleteSpace(_ sender: Any?) {
    guard let window = spacesWindow else { return }
    window.spaceAction("delete", window.state.current)
  }

  // MARK: Welcome again

  /// Ray › Show Welcome Again (⌥ over Settings…): the first run from its welcome, for anyone who never saw it (an
  /// existing Settings.json counts as onboarded). Over the frontmost normal window, never a private one.
  @objc func showWelcomeAgain(_ sender: Any?) {
    let front = NSApp.orderedWindows.lazy.compactMap { shown in self.windows.first { $0.window === shown && !$0.isPrivate } }.first
    let window = front ?? openMainWindow()
    if let window, !launchedInBackground { window.window.makeKeyAndOrderFront(nil) }
    window?.showOnboarding(.firstRun)
  }
}

extension AppController: NSMenuItemValidation {
  // MARK: Menu validation

  /// The menu's, and the command bar's too: the bar offers a command only while this enables it.
  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(selectSpace(_:)):
      guard let window = spacesWindow else { return false }
      let index = item.tag >= 9 ? window.spaceCount - 1 : item.tag - 1
      let spaces = window.state.spaces
      if spaces.indices.contains(index) {
        item.title = item.tag >= 9 ? "Last Space" : spaces[index].name
        item.state = index == window.currentSpaceIndex ? .on : .off
        return true
      }
      return false
    case #selector(nextSpace(_:)): return spacesWindow.map { $0.currentSpaceIndex < $0.spaceCount - 1 } ?? false
    case #selector(previousSpace(_:)): return spacesWindow.map { $0.currentSpaceIndex > 0 } ?? false
    case #selector(newSpace(_:)), #selector(editSpace(_:)): return spacesWindow != nil
    case #selector(deleteSpace(_:)): return (spacesWindow?.spaceCount ?? 0) > 1
    case #selector(goBack(_:)): return frontWindowTab.map(\.canGoBack) ?? current?.canGoBack ?? false
    case #selector(goForward(_:)): return frontWindowTab.map(\.canGoForward) ?? current?.canGoForward ?? false
    case #selector(checkForUpdates(_:)): return Updater.shared.canCheck
    case #selector(toggleToolbar(_:)):
      item.state = current?.toolbarShown == true ? .on : .off
      return current != nil
    case #selector(toggleFullAddress(_:)):
      item.state = current?.fullAddressShown == true ? .on : .off
      return current?.toolbarShown == true
    case #selector(closeTab(_:)):
      if LittleRay.key != nil {
        item.title = "Close Window"
        return true
      }
      item.title = current?.activeEntry == nil || SettingsWindowController.shared.isKey ? "Close Window" : "Close Tab"
      return current != nil || SettingsWindowController.shared.isKey
    case #selector(openLittleRayInRay(_:)):
      return LittleRay.key != nil
    case #selector(reload(_:)), #selector(reloadIgnoringCache(_:)), #selector(toggleDevTools(_:)), #selector(zoomIn(_:)),
         #selector(zoomOut(_:)), #selector(actualSize(_:)):
      return frontWindowTab != nil || (!frontWindowIsKey && current?.activeTab != nil)
    case #selector(printPage(_:)), #selector(printWithSystemDialog(_:)), #selector(savePage(_:)):
      return !frontWindowIsKey && current?.activeTab != nil
    case #selector(viewSource(_:)):
      return !frontWindowIsKey && current?.viewSourceURL != nil
    case #selector(taskManager(_:)):
      return current != nil
    case #selector(togglePin(_:)):
      item.title = current?.activeEntry.map { $0.kind != .today } == true ? "Unpin Tab" : "Pin Tab"
      return current?.activeEntry != nil
    case #selector(bookmarkTab(_:)):
      return current?.bookmarkableURL != nil
    case #selector(bookmarkAllTabs(_:)):
      return current?.state.today.contains { !$0.isFolder } == true
    case #selector(backToPinned(_:)):
      return current?.activeEntry?.isAwayFromPinned == true
    case #selector(clearToday(_:)):
      return current?.state.today.isEmpty == false
    case #selector(copyURL(_:)), #selector(copyURLAsMarkdown(_:)):
      return current?.activeEntry.map { !$0.currentURL.isEmpty } ?? false
    case #selector(pasteURLAsNewTab(_:)):
      return current != nil && BrowserWindowController.pasteboard.string(forType: .string)?
        .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    case #selector(find(_:)), #selector(findNext(_:)), #selector(findPrevious(_:)), #selector(toggleSiteControls(_:)):
      return !frontWindowIsKey && current?.activeTab != nil
    default: return true
    }
  }
}
