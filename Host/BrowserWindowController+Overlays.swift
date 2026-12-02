import AppKit

extension BrowserWindowController {
  // MARK: Permission prompts

  // MARK: Password prompts

  var pageFrame: NSRect { pages.frame }

  func window(_ window: RayCoreWindow, passwordPrompt prompt: [String: Any], for tab: RayCoreTab) {
    passwords.add(prompt, tab: tab)
  }

  // MARK: Autofill prompts

  func window(_ window: RayCoreWindow, autofillPrompt prompt: [String: Any], for tab: RayCoreTab) {
    autofill.add(prompt, tab: tab)
  }

  func showPagePrompts() {
    DispatchQueue.main.async { [weak self] in
      self?.passwords.update()
      self?.autofill.update()
    }
  }

  func tab(_ tab: RayCoreTab, didShowAutofillSuggestions items: [[String: String]]) {
    autofillSuggestions = ["count": items.count, "types": items.map { $0["type"] ?? "" }, "tab": Int(tab.tabId)]
    logState("autofillSuggestions")
  }

  // MARK: Page prompts

  func placeCrashedPage(_ view: CrashedPageView) {
    if view.superview !== root { root.addSubview(view, positioned: .above, relativeTo: pages) }
    view.frame = pages.frame
    view.layer?.cornerRadius = pages.cornerRadius
  }

  func tab(_ tab: RayCoreTab, externalAppRequest request: [String: Any]) {
    pageQuestions.appLink(request, tab: tab)
  }

  func tabBecameUnresponsive(_ tab: RayCoreTab) { pageQuestions.unresponsive(tab) }
  func tabBecameResponsive(_ tab: RayCoreTab) { pageQuestions.responsive(tab) }

  func tab(_ tab: RayCoreTab, didBlockPopup popup: [String: String]) {
    popups.blocked(popup, tab: tab)
  }

  func tab(_ tab: RayCoreTab, rendererGone status: String, code: Int32) {
    TestEnvironment.log("tab \(tab.tabId) renderer gone (\(status) \(code))")
    crashedPages.rendererGone(tab, status: status, code: Int(code))
  }

  func window(_ window: RayCoreWindow, confirmCloseWithDownloads count: Int32, completion: @escaping (Bool) -> Void) {
    CloseWarnings.confirmDownloads(Int(count), quitting: AppController.shared.quitting, on: self, then: completion)
  }

  // MARK: Screen sharing

  func tab(_ tab: RayCoreTab, didChangeMediaAccess access: [String: NSNumber]) {
    ScreenShares.shared.accessChanged(tab, screen: access["screen"]?.boolValue == true)
  }

  func placeSharedPageRing(_ ring: SharedPageRing) {
    if ring.superview !== root { root.addSubview(ring, positioned: .above, relativeTo: crashedPages.view?.superview === root ? crashedPages.view : pages) }
    ring.frame = pages.frame
    ring.layer?.cornerRadius = pages.cornerRadius
    ring.needsLayout = true
  }

  func tabPicture(of entry: SidebarEntry) -> CGImage? { tabPictures.picture(of: entry) }

  func refreshRow(_ entry: SidebarEntry) { sidebar.refresh(entry) }

  func pressShareMark(of id: UUID) -> Bool { sidebar.pressShareMark(of: id) }

  // MARK: Panels

  /// Where a question drops from (an install prompt, a warning): the page's top centre, under the address bar.
  var questionAnchor: PanelAnchor {
    PanelAnchor(rect: { [weak self] in
      guard let self else { return .zero }
      return NSRect(x: self.pages.frame.midX, y: self.pages.frame.maxY - 10 + Panels.gap, width: 0, height: 0)
    }, below: true, align: .center)
  }

  // MARK: Notes

  func layoutNotes() {
    let clearance = findBar.map { $0.frame.height + 12 - Notes.inset + 8 } ?? 0
    notes.layout(in: pages.frame, topTrailingClearance: max(0, clearance))
    linkPreview.layout(in: pages.frame)
    swipeIndicator.layout(in: pages.frame, radius: pages.cornerRadius)
  }

  // MARK: Link preview

  func tab(_ tab: RayCoreTab, didChangeStatusText text: String) {
    guard !closing, tab === activeTab else { return }
    linkPreview.status(text)
  }

  // MARK: Swipe indicator

  #if RAY_TEST_HOOKS
  var activePageView: NSView? { activeTab?.view }
  #endif

  // MARK: Find in page

  func showFind() {
    guard let tab = activeTab else { return }
    if findTab !== tab { closeFind() }
    let bar = findBar ?? FindBarView(frame: .zero)
    if findBar == nil {
      bar.delegate = self
      root.addSubview(bar, positioned: .above, relativeTo: pages)
      findBar = bar
      layout()
      bar.animateIn()
    }
    findTab = tab
    bar.prefill(lastFindText)
    bar.focus()
    logState("find")
  }

  /// ⌘G / ⇧⌘G: the next match; with the bar closed, the bar opens with the last search and finds it (Chrome's).
  func findAgain(forward: Bool) {
    if findBar == nil || findTab !== activeTab { showFind() }
    guard let findBar, !findBar.text.isEmpty else { return }
    forward ? findBar.findNext() : findBar.findPrevious()
  }

  func closeFind() {
    guard let findBar else { return }
    findTab?.stopFinding()
    findBar.removeFromSuperview()
    self.findBar = nil
    layoutNotes()
    let tab = findTab
    findTab = nil
    if let tab, tab === activeTab { focusPage(tab) }
    logState("find")
  }

  func findBar(_ bar: FindBarView, find text: String, forward: Bool) {
    lastFindText = text
    findTab?.find(text, forward: forward)
  }

  func findBarClose(_ bar: FindBarView) { closeFind() }

  // MARK: Site controls

  func toggleSiteControls() {
    siteControls == nil ? showSiteControls() : closeSiteControls()
  }

  func showSiteControls() {
    guard siteControls == nil, let entry = activeEntry, entry.isLive, let tab = entry.tab, !tab.closed else { return }
    extensions.refresh()
    let enabled = extensions.items.filter(\.enabled)
    let states = tab.actionStates(forExtensions: enabled.map(\.id))
    let items = enabled.map { item -> SiteControlsView.Extension in
      let state = states[item.id] as? [String: Any]
      return .init(id: item.id, name: item.name,
                   icon: extensions.icon(for: item, state: state),
                   enabled: state?["enabled"] as? Bool ?? true)
    }
    let level = ConnectionLook.level(tab.securityInfo) ?? "none"
    let isInternal = URLComponents(string: AddressInput.innerURL(of: tab.url))?.scheme.map { ["chrome", AddressInput.internalScheme].contains($0) } ?? false
    let panel = SiteControlsView(
      origin: tab.committedOrigin, url: tab.url, profile: profile, security: level, isInternal: isInternal, extensions: items,
      zoom: tab.zoomFactor, defaultZoom: RaySettings.shared[.defaultZoom],
      resetZoom: { [weak self, weak tab] in if let tab { self?.resetZoom(of: tab) } })
    panel.onAction = { [weak self, weak tab] action in
      guard let self, let tab, !tab.closed else { return }
      self.siteControlsAction(action, tab: tab)
    }
    panel.onClose = { [weak self] in self?.closeSiteControls() }
    if siteAnchor.superview !== root { root.addSubview(siteAnchor) }
    siteControls = panel
    layoutSiteControls()
    // Under the sliders button: the page address bar's right end, or the sidebar's address field; with neither on
    // screen, the page's top right.
    let inSidebar = siteControlsInSidebar
    let button: HoverIconButton = inSidebar ? sidebar.siteButton : toolbar.siteButton
    let anchor = PanelAnchor(rect: { [weak self] in self?.siteControlsAnchor ?? .zero }, below: true,
                             align: inSidebar ? .leading : .trailing, button: button,
                             hold: { [weak button] held in button?.isHeld = held })
    let handle = panels.open(PanelSpec(
      name: "siteControls", content: panel, anchor: anchor,
      closesOn: [.outsideClick, .escape, .tabSwitch, .windowInactive, .otherSite], origin: tab.committedOrigin,
      overSidebar: inSidebar,
      onClose: { [weak self, weak panel] in
        guard let self, self.siteControls === panel else { return }
        self.siteControls = nil
        self.siteControlsPanel = nil
        self.logState("siteControls")
      }))
    siteControlsPanel = handle
    panel.onResize = { handle.contentChanged() }
    panel.onPage = { [weak panel] page in
      guard let panel else { return }
      handle.show(page ?? panel)
    }
    logState("siteControls")
  }

  func closeSiteControls() {
    guard siteControls != nil else { return }
    siteControlsPanel?.close()
  }

  var siteControlsInSidebar: Bool {
    !toolbarShown && sidebar.showsAddress && (!state.sidebarHidden || peeking) && !sidebar.siteButton.isHidden
  }

  /// The sliders button's frame: the sidebar's, or the address bar's right end 2 pt above its bottom, or (neither on
  /// screen) the page's top right.
  private var siteControlsAnchor: NSRect {
    if siteControlsInSidebar || siteControls != nil && panels.holdsSidebar {
      let button = sidebar.siteButton
      return button.convert(button.bounds, to: root)
    }
    let right = toolbarShown ? toolbar.frame.maxX - 4 : pages.frame.maxX - 8
    let top = toolbarShown ? toolbar.frame.minY - 2 + Panels.gap : pages.frame.maxY - 8 + Panels.gap
    return NSRect(x: right - 28, y: top, width: 28, height: 1)
  }

  func layoutSiteControls() {
    let anchor = siteControlsAnchor
    siteAnchor.frame = NSRect(x: anchor.minX, y: anchor.minY - Panels.gap - 1, width: anchor.width, height: 1)
    panels.layout()
  }

  private func siteControlsAction(_ action: SiteControlsView.Action, tab: RayCoreTab) {
    let origin = siteControls?.origin
    closeSiteControls()
    switch action {
    case .share:
      guard let url = URL(string: tab.url), !tab.url.isEmpty else { return }
      NSSharingServicePicker(items: [url]).show(relativeTo: siteAnchor.bounds, of: siteAnchor, preferredEdge: .minY)
    case .copyLink: copyURL()
    case .find: showFind()
    case .cast:
      if !tab.showCastDialog() { notes.show(Note("Casting isn't available on this page", icon: .warning, spot: .bottom)) }
    case .addExtension: openToday("https://chromewebstore.google.com/category/extensions", after: nil, foreground: true)
    case .runExtension(let id): extensions.run(id, on: tab, anchor: siteAnchor)
    case .siteSettings:
      SettingsWindowController.shared.show(pane: SettingPane.privacy.rawValue)
      if let origin, !isPrivate { (SettingsPanes.content(for: .privacy) as? PrivacyPaneContent)?.reveal(origin) }
    case .developerTools: toggleDevTools()
    case .clearData:
      guard let origin, URLComponents(string: origin)?.host != nil else { return }
      EngineCalls.call("ac_site_data_clear", profile: profile, args: ["origin": origin, "offTheRecord": isPrivate]) { [weak self, weak tab] _ in
        tab?.userReload()
        self?.notes.show(Note("Cleared Site Data", icon: .done, spot: .top))
      }
    }
  }

  func siteControlsCommand(_ words: [String]) -> Bool {
    guard let panel = siteControls else { return false }
    switch words.first {
    case "press": return words.count == 2 && panel.press(words[1])
    case "set":
      guard words.count == 3 else { return false }
      panel.set(words[1], to: words[2]) { [weak self] in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.logState("siteControls") }
      }
      return true
    default: return false
    }
  }

  func snapshotSiteControls(to path: String) -> Bool {
    guard let panel = siteControls else { return false }
    for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      let old = panel.appearance
      panel.appearance = NSAppearance(named: appearance)
      panel.layoutSubtreeIfNeeded()
      panel.displayIfNeeded()
      defer { panel.appearance = old }
      guard let rep = panel.displayedBitmap() else { return false }
      let image = NSImage(size: panel.bounds.size)
      image.lockFocus()
      panel.effectiveAppearance.performAsCurrentDrawingAppearance { SurfaceBackdrop.solidFill.setFill() }
      NSBezierPath(roundedRect: NSRect(origin: .zero, size: panel.bounds.size), xRadius: 14, yRadius: 14).fill()
      rep.draw(in: NSRect(origin: .zero, size: panel.bounds.size))
      image.unlockFocus()
      guard let tiff = image.tiffRepresentation,
            let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return false }
      guard (try? png.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-\(name).png")))) != nil
      else { return false }
    }
    return true
  }

  @objc private func windowBecameKey() { AppController.shared.noteFocused(self) }

  func present(background: Bool) {
    AppController.shared.noteFocused(self)
    NotificationCenter.default.addObserver(self, selector: #selector(windowBecameKey), name: NSWindow.didBecomeKeyNotification, object: window)
    extensions.refresh()
    _ = downloads
    window.center()
    if background {
      coreWindow.showInactive()
    } else {
      window.makeKeyAndOrderFront(nil)
      if state.fullScreen == true {
        DispatchQueue.main.async { [weak self] in
          guard let self, !self.isFullScreen else { return }
          self.window.toggleFullScreen(nil)
        }
      }
    }
    layout()
  }

  func restore(startURL: String?, fresh: Bool = false) {
    // A Space on a profile of its own: its tabs open once the engine has that profile.
    if !isPrivate, let directory = state.current.profile, spaceProfiles[directory] == nil {
      withProfile(directory) { [weak self] _ in self?.restore(startURL: startURL, fresh: fresh) }
      return
    }
    // As a Space switch: the tab it was on, else its first Today tab, never a pinned tab it wasn't on.
    if !fresh, let entry = activeEntry.flatMap({ $0.isFolder ? nil : $0 }) ?? state.today.first(where: { !$0.isFolder }) {
      select(entry)
    } else if !fresh, startURL == nil, state.shownEntries.contains(where: { !$0.isFolder }) {
      showNothing()
    } else if let startURL {
      openToday(startURL, after: nil, foreground: true)
    } else {
      beginNewTab()
    }
  }

  func prepareForQuit() {
    guard !closing else { return }
    store.saveNow(state)
    closing = true
  }

  func resumeAfterCancelledQuit() {
    guard closing else { return }
    closing = false
    for entry in state.allEntries where entry.tab?.closed == true {
      entry.tab = nil
      if entry.kind == .today { state.remove(entry) }
    }
    changed("quitCancelled")
  }
}
