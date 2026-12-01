import AppKit

extension BrowserWindowController {
  // MARK: Picture in picture

  /// Chrome opened or closed a picture-in-picture window for a tab: by the page, by hand, or automatically when the tab
  /// or the window was left. Chrome's window is all the UI.
  func tab(_ tab: RayCoreTab, didChangePictureInPicture change: [String: Any]) {
    guard !closing, let entry = state.entry(for: tab) else { return }
    let step: [String: Any] = [
      "entry": entry.id.uuidString, "kind": change["kind"] as? String ?? "", "active": change["active"] as? Bool ?? false,
      "tabShown": tab === pages.shown && pages.windowSeen, "auto": tab.autoPictureInPictureIsChromes,
    ]
    pictureInPictureSteps = Array((pictureInPictureSteps + [step]).suffix(20))
    logState("pictureInPicture")
  }

  func fakeWindowSight(_ seen: Bool?) {
    pages.fakeSight = seen
    logState("windowSight")
  }

  // MARK: Pop-up windows

  /// A pop-up window's page as a Today tab (its Open as Tab, or a tab it opened), right after `openerID`'s tab.
  func adoptFromPopup(_ tab: RayCoreTab, after openerID: UUID?, foreground: Bool, in space: Space? = nil) {
    guard !tab.closed, !closing else { return }
    let entry = SidebarEntry(kind: .today, url: tab.url, title: tab.title)
    entry.openerID = openerID
    insertToday(entry, after: openerID.flatMap { state.entry(id: $0) }, in: space)
    popupAdoptions[ObjectIdentifier(tab)] = entry
    coreWindow.adoptTab(tab)
    // The engine may insert it later (adopting from inside a tab strip notification is put off).
    DispatchQueue.main.async { [weak self, weak tab] in
      guard let self, let tab, !tab.closed else { return }
      if let waiting = self.popupAdoptions.removeValue(forKey: ObjectIdentifier(tab)), waiting.tab == nil { self.bind(waiting, tab) }
      guard self.state.entry(id: entry.id) === entry else { return }
      if foreground { self.select(entry) } else {
        entry.unseen = true
        self.changed("insert")
      }
    }
    changed("insert")
  }

  // MARK: Settings

  /// An older Sidebar.json kept View › Show Full Address and View › Show Address Bar on Page; they're settings now.
  /// Moved once, then cleared.
  func migrateLegacySettings() {
    guard !isPrivate, state.fullAddress != nil || state.pageToolbar != nil else { return }
    if state.fullAddress == false { RaySettings.shared.set(.minimalURL, true) }
    if state.pageToolbar == false { RaySettings.shared.set(.pageAddressBar, false) }
    state.fullAddress = nil
    state.pageToolbar = nil
    store.save(state)
  }

  func observeSettings() {
    let settings = RaySettings.shared
    PasswordPrompts.followSetting()
    AutoPictureInPicture.start()
    settingObservations = [
      settings.observe([.minimalURL, .loadingProgress]) { [weak self] in
        guard let self else { return }
        self.layout()
        self.updateToolbarLoading()
        if let tab = self.activeTab { self.pages.updateProgress(for: tab) }
      },
      settings.observe(.pageAddressBar) { [weak self] _ in
        guard let self else { return }
        self.layout()
        self.updateToolbar()
        self.logState("toolbar")
      },
      settings.observe(.showSidebarButton) { [weak self] _ in self?.applySidebarButton() },
      settings.observe(.fadeUnloadedTabs) { [weak self] _ in self?.reloadSidebar() },
      settings.observe(.defaultZoom) { [weak self] _ in self?.settleZoomOfAllTabs() },
      settings.observe(.recentTabCycling) { [weak self] _ in self?.endTabCycle() },
      settings.observe(AnySettingKey.all) { [weak self] in self?.logState("settings") },
    ]
    applySidebarButton()
  }

  private func applySidebarButton() {
    let shown = RaySettings.shared[.showSidebarButton]
    sidebar.showsToggle = shown
    toolbar.showsSidebarButton = shown
  }

  @objc func profileColorChanged() {
    root.setNeedsDisplayRecursively()
    pages.refreshAccent()
    toolbar.refreshAccent()
    sidebar.setDownloads(progress: lastDownloadProgress)
    logState("theme")
  }

  func showNativeSettings(for url: String) -> Bool {
    guard let pane = AddressInput.nativeSettingsPane(for: url) else { return false }
    SettingsWindowController.shared.show(pane: pane)
    return true
  }

  /// A tab that ended up on that page (Chrome's settings navigated itself there, or a link opened it): the window
  /// opens, and the tab goes back to where it was, or closes if it has nowhere to go back to.
  func leaveNativeSettings(_ tab: RayCoreTab, _ entry: SidebarEntry, pane: String) {
    SettingsWindowController.shared.show(pane: pane)
    if tab.canGoBack {
      tab.goBack()
    } else if entry.kind == .today {
      tab.close()
    } else if let home = entry.pinnedURL, AddressInput.nativeSettingsPane(for: home) == nil {
      tab.loadURL(home, userInitiated: true)
    }
  }

  // MARK: Page zoom

  /// Settings › Page zoom is Ray's own: the engine keeps zoom per host, so Ray sets the default when a navigation commits on
  /// a host the user hasn't zoomed, and remembers the hosts they did zoom (⌘+ / ⌘−) so those keep their level.
  private func zoomHost(of tab: RayCoreTab) -> String? {
    guard let origin = tab.committedOrigin, let components = URLComponents(string: origin),
          let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
          let host = components.host?.lowercased(), !host.isEmpty else { return nil }
    return host
  }

  private func isUserZoomed(_ host: String) -> Bool {
    RaySettings.shared.isZoomed(host) || privateZoomed.contains(host)
  }

  private func setZoom(_ tab: RayCoreTab, to factor: Double) {
    guard abs(tab.zoomFactor - factor) > 0.002 else { return }
    applyingZoom = true
    tab.zoomFactor = factor
    applyingZoom = false
  }

  /// A tab's page just committed, or the default changed: a host the user zoomed keeps its own level, any other gets the
  /// default.
  func settleZoom(of tab: RayCoreTab) {
    guard !closing, !tab.closed, let host = zoomHost(of: tab) else {
      zoomHosts[tab.tabId] = nil
      return
    }
    zoomHosts[tab.tabId] = host
    if !isUserZoomed(host) { setZoom(tab, to: RaySettings.shared[.defaultZoom]) }
  }

  func settleZoomOfAllTabs() { tabs.forEach(settleZoom(of:)) }

  /// The engine says a tab's zoom changed. While Ray is setting it, or a navigation is still settling (the host
  /// isn't the one Ray last settled), that's not the user; anything else on a host that isn't marked yet is.
  func noteZoomChanged(_ tab: RayCoreTab) {
    guard !applyingZoom, !closing, let host = zoomHost(of: tab), zoomHosts[tab.tabId] == host, !isUserZoomed(host),
          abs(tab.zoomFactor - RaySettings.shared[.defaultZoom]) > 0.002 else { return }
    if isPrivate { privateZoomed.insert(host) } else { RaySettings.shared.markZoomed(host) }
    logState("zoom")
  }

  func resetZoom(of tab: RayCoreTab) {
    guard let host = zoomHost(of: tab) else {
      tab.zoomFactor = 1
      return
    }
    if isPrivate { privateZoomed.remove(host) } else { RaySettings.shared.unmarkZoomed(host) }
    setZoom(tab, to: RaySettings.shared[.defaultZoom])
    logState("zoom")
  }

  /// View › Zoom In, Zoom Out and Actual Size: a step as the engine takes it, or back to the default, with a "110%" note.
  func zoomCommand(_ word: String) -> Bool {
    guard let tab = activeTab else { return false }
    switch word {
    case "in", "out":
      // The engine reports the new level in tabDidChangeZoom; a step past the limits changes nothing, so the
      // indicator shows the level as it is.
      zoomIndicatorTab = tab
      let before = tab.zoomFactor
      tab.zoomStep(word == "in" ? 1 : -1)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self, weak tab] in
        guard let self, let tab, self.zoomIndicatorTab === tab else { return }
        if abs(tab.zoomFactor - before) < 0.002 { self.showZoomIndicator(for: tab) }
        self.zoomIndicatorTab = nil
      }
    case "reset":
      resetZoom(of: tab)
      showZoomIndicator(for: tab)
    default: return false
    }
    return true
  }

  func showZoomIndicator(for tab: RayCoreTab) {
    zoomIndicatorTab = nil
    guard tab === activeTab else { return }
    notes.show(.zoom(tab.zoomFactor))
  }

  // MARK: Page commands

  /// Chrome's own commands Ray's menus run (chrome/app/chrome_command_ids.h).
  enum ChromeCommand: Int32 {
    case print = 35003, savePage = 35004, systemPrint = 35007, taskManager = 40006
  }

  func runChromeCommand(_ command: ChromeCommand) {
    // Print and Save Page As act on the page; Task Manager only needs the window's profile.
    let ran: Bool
    if let tab = activeTab {
      ran = tab.executeChromeCommand(command.rawValue)
    } else if command == .taskManager {
      ran = coreWindow.executeChromeCommand(command.rawValue, profile: profile)
    } else {
      return
    }
    lastChromeCommand = ("\(command)", ran)
    logState("chromeCommand")
  }

  var viewSourceURL: String? {
    guard let entry = activeEntry, entry.isLive, let scheme = URLComponents(string: entry.currentURL)?.scheme?.lowercased(),
          ["http", "https", "file"].contains(scheme) else { return nil }
    return "view-source:" + entry.currentURL
  }

  /// View › View Source (⌥⌘U): the source in a new tab after the page.
  func viewSource() {
    guard let url = viewSourceURL else { return }
    openToday(url, after: activeEntry, foreground: true)
  }

  func showPage(_ url: String) {
    let wanted = url.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
    if let open = state.allEntries.first(where: {
      $0.isLive && $0.currentURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased() == wanted
    }) {
      select(open)
    } else {
      openToday(url, after: activeEntry, foreground: true)
    }
  }
}
