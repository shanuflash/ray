import AppKit

extension BrowserWindowController {
  // MARK: Command bar

  /// ⌘T (`toggles`: a second ⌘T closes the bar), New Tab, New Tab in Folder.
  func beginNewTab(toggles: Bool = false) {
    openCommandBar(.newTab, query: "", toggles: toggles)
  }

  /// ⌘L (`toggles`: a second ⌘L closes it), or a click on the address.
  func focusAddress(toggles: Bool = false) {
    openCommandBar(.currentTab, query: activeEntry.map { AddressInput.display(for: $0.currentURL) } ?? "", toggles: toggles)
  }

  /// ⇧⌘C: the current page's full URL to the clipboard, and a "Copied Current URL" note with a share button.
  func copyURL() {
    // With several tabs selected, all their links.
    if sidebar.selection.count > 1 { return copyLinks(sidebar.selection) }
    guard let page = activeEntry?.currentURL, !page.isEmpty else { return }
    let url = AddressInput.withoutTrackers(page)
    let pasteboard = Self.pasteboard
    pasteboard.clearContents()
    pasteboard.setString(url, forType: .string)
    notes.show(.copied("Copied Current URL") { button in
      guard let link = URL(string: url) else { return }
      NSSharingServicePicker(items: [link]).show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    })
    logState("copyURL")
  }

  /// Edit › Copy URL as Markdown (⇧⌥⌘C): `[title](url)`.
  func copyURLAsMarkdown() {
    guard let entry = activeEntry, !entry.currentURL.isEmpty else { return }
    let title = (entry.displayTitle.isEmpty ? AddressInput.display(for: entry.currentURL) : entry.displayTitle)
      .components(separatedBy: .newlines).joined(separator: " ")
    let escaped = title.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "[", with: "\\[")
      .replacingOccurrences(of: "]", with: "\\]")
    let url = AddressInput.withoutTrackers(entry.currentURL).replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
    let pasteboard = Self.pasteboard
    pasteboard.clearContents()
    pasteboard.setString("[\(escaped)](\(url))", forType: .string)
    notes.show(Note("Copied URL as Markdown", icon: .symbol("link"), lasts: .seconds(3)))
    logState("copyURL")
  }

  /// File › Paste URL as New Tab (⌥⌘V): what's on the clipboard, as if typed in ⌘T's bar and entered.
  func pasteURLAsNewTab() {
    guard let text = Self.pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
          !text.isEmpty, text.count <= 8_192, let url = AddressInput.url(for: text) else { return }
    closeCommandBar(focus: false)
    if showNativeSettings(for: url) { return }
    openToday(url, after: nil, foreground: true)
  }

  func copyLinks(_ entries: [SidebarEntry]) {
    let links = entries.filter { !$0.isFolder }.map(\.currentURL).filter { !$0.isEmpty }.map(AddressInput.withoutTrackers)
    guard !links.isEmpty else { return }
    let pasteboard = Self.pasteboard
    pasteboard.clearContents()
    pasteboard.setString(links.joined(separator: "\n"), forType: .string)
    notes.show(.copied(links.count == 1 ? "Copied Link" : "Copied \(links.count) Links") { button in
      let urls = links.compactMap(URL.init(string:))
      NSSharingServicePicker(items: urls).show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    })
    logState("copyURL")
  }

  /// Test instances copy to a pasteboard of their own so checks never touch the user's clipboard.
  static let pasteboard = TestEnvironment["RAY_PASTEBOARD"].map { NSPasteboard(name: .init($0)) } ?? .general

  private func openCommandBar(_ mode: CommandBarMode, query: String, toggles: Bool = false) {
    // Nothing opens under the onboarding's veil (⌘T there would type into a bar you can't see).
    guard onboarding == nil else { return }
    let mode = activeEntry == nil ? .newTab : mode
    if toggles, commandBar != nil, commandBarMode == mode { return closeCommandBar(focus: true) }
    commandBarMode = mode
    let bar = commandBar ?? CommandBarView(frame: root.bounds)
    if commandBar == nil {
      bar.autoresizingMask = [.width, .height]
      bar.delegate = self
      bar.onSelectionChange = { [weak self] in self?.logState("commandBarSelection") }
      // A site search of the user's has no brand colour: its site's icon's.
      bar.iconColor = { [weak self] scope in self?.favicons.accent(for: Self.siteRoot(of: scope)) }
      root.addSubview(bar)
      commandBar = bar
    }
    searches.warm()
    sidebar.setNewTabActive(commandBarMode == .newTab)
    bar.present(query: query)
    refreshSuggestions()
    // A private window doesn't suggest from your history.
    if !isPrivate { history.refresh(profile: profile) { [weak self] in self?.refreshSuggestions() } }
  }

  /// ⌘L's bar still holding the page's own address, untouched: no rows, and Return reloads.
  private var addressUnchanged: Bool {
    guard let bar = commandBar, commandBarMode == .currentTab, bar.scope == nil, let url = activeEntry?.currentURL else { return false }
    return bar.typed == url || bar.typed == AddressInput.display(for: url)
  }

  private func refreshSuggestions() {
    guard let bar = commandBar else { return }
    if addressUnchanged {
      bar.show([])
      bar.offer(nil)
      logState("commandBar")
      return
    }
    let query = bar.typed
    // Scoped to a site search: only that search, nothing from tabs, history or the engine's suggestions.
    if let scope = bar.scope {
      bar.show(Suggestions.scoped(scope, query: query))
      bar.offer(nil)
      logState("commandBar")
      return
    }
    let wantsSearches = Suggestions.wantsSearchSuggestions(for: query)
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    Suggestions.spaceName = { [weak self] tab in
      guard let self, let entry = self.state.entry(id: tab.id), let space = self.state.space(of: entry),
            space !== self.state.current else { return nil }
      return space.name
    }
    let rows = Suggestions.build(
      query: query, tabs: barTabs, active: activeEntry?.id, history: history.entries,
      searches: wantsSearches ? searches.current(for: trimmed) : [], bookmarks: Bookmarks.shared.barItems,
      actions: BarActions.available,
      settings: SettingsSearch.barMatches, frecency: history.frecency(of:), favicon: favicons.image(for:),
      name: { [weak self] tab in self?.state.entry(id: tab.id)?.customTitle },
      lastUsed: { [weak self] tab in self?.state.entry(id: tab.id)?.lastUsed ?? .distantPast })
    bar.show(Suggestions.fewerFromOtherSpaces(rows, query: trimmed))
    let offered = SearchEngines.offer(for: query, use: history.use(ofHost:))
    bar.offer(offered)
    preconnect(to: rows.first)
    var pages = rows.compactMap { row -> String? in
      if case .history(let url) = row.kind { return url }
      if case .bookmark(let url) = row.kind { return url }
      return nil
    }
    // An offered site search of the user's: its icon, for its colour once scoped.
    if let offered, offered.brand == nil { pages.append(Self.siteRoot(of: offered)) }
    favicons.load(pages, profile: profile) { [weak self] in self?.refreshSuggestions() }
    logState("commandBar")
  }

  static func debugScope(of bar: CommandBarView) -> [String: Any]? {
    guard let scope = bar.scope else { return nil }
    let look = bar.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) ?? .aqua
    var logged: [String: Any] = ["name": scope.name, "keyword": scope.keyword, "brand": scope.brand ?? NSNull()]
    if let fill = bar.scopeFill {
      logged["fill"] = ProfileColor.hex(of: fill, appearance: look)
      logged["ink"] = ProfileColor.hex(of: CommandBarView.brandInk(on: fill), appearance: look)
    }
    return logged
  }

  private static func siteRoot(of scope: SearchScope) -> String {
    guard let components = URLComponents(string: scope.template.replacingOccurrences(of: "%s", with: "")),
          let scheme = components.scheme, let host = components.host else { return scope.template }
    return "\(scheme)://\(host)/"
  }

  private func requestSearchSuggestions() {
    guard let bar = commandBar, bar.scope == nil else { return }
    let query = bar.typed.trimmingCharacters(in: .whitespacesAndNewlines)
    guard Suggestions.wantsSearchSuggestions(for: query) else { return }
    searches.fetch(query) { [weak self] in self?.refreshSuggestions() }
  }

  func closeCommandBar(focus: Bool) {
    guard let bar = commandBar else { return }
    commandBar = nil
    bar.removeFromSuperview()
    preconnected.removeAll()
    sidebar.setNewTabActive(false)
    newTabFolder = nil
    if focus, let tab = activeTab { focusPage(tab) }
    logState("commandBar")
  }

  func commandBar(_ bar: CommandBarView, queryChanged query: String) {
    refreshSuggestions()
    requestSearchSuggestions()
  }

  func commandBarReturn(command: Bool) -> Bool {
    guard let bar = commandBar else { return false }
    bar.returnPressed(modifiers: command ? .command : [])
    return true
  }

  func commandBarReturnWithoutRow(_ bar: CommandBarView, newTab: Bool) {
    guard addressUnchanged, let entry = activeEntry, let tab = activeTab else { return }
    let url = entry.currentURL
    closeCommandBar(focus: false)
    if newTab {
      openToday(url, after: entry, foreground: true)
    } else {
      tab.userReload()
      focusPage(tab)
    }
  }

  func commandBar(_ bar: CommandBarView, passesClickAt point: NSPoint) -> Bool {
    // The sidebar, docked or peeking: a click there switches tabs (closing the bar) or opens a folder.
    guard !sidebar.isHidden, sidebar.window != nil else { return false }
    let local = sidebar.convert(point, from: nil)
    guard sidebar.bounds.contains(local) else { return false }
    return sidebar.superview === floating ? peeking : dockSpring.value > 0.5
  }

  func commandBar(_ bar: CommandBarView, choose suggestion: Suggestion, newTab: Bool) {
    let mode = commandBarMode
    let folder = newTabFolder
    closeCommandBar(focus: false)
    // New Tab in Folder: the tab this opens goes into the folder; anything else forgets it.
    newTabFolder = mode == .newTab ? folder : nil
    defer { newTabFolder = nil }
    let url: String
    switch suggestion.kind {
    case .tab(let tab):
      // A sleeping tab wakes where it is: never a second copy of it in Today.
      if let entry = state.entry(id: tab.id) { select(entry) }
      return
    case .action(let action):
      // The menu command, in this window: the bar closed first, so what it opens (Find, a panel) takes the focus.
      if let tab = activeTab { focusPage(tab) }
      AppController.shared.noteFocused(self)
      BarActions.run(action)
      return
    case .setting(let target):
      // Ray's Settings window, at that pane, scrolled to the row, which flashes.
      if let tab = activeTab { focusPage(tab) }
      SettingsWindowController.shared.reveal(target)
      return
    case .url(let target), .search(let target), .history(let target), .bookmark(let target):
      url = target
    }
    // ray://settings/appearance is Ray's own Settings window, never a page.
    if showNativeSettings(for: url) { return }
    if newTab, mode == .currentTab, let entry = activeEntry {
      // ⌘↩ from ⌘L: a new tab beside this one.
      openToday(url, after: entry, foreground: true)
    } else if mode == .newTab || activeTab == nil || newTab {
      openToday(url, after: nil, foreground: true)
    } else if let tab = activeTab {
      // A page the user goes to by hand is no longer one a link opened: Back won't close it.
      activeEntry?.openerID = nil
      tab.userLoad(url)
      focusPage(tab)
    }
  }

  func commandBarDismiss(_ bar: CommandBarView) {
    closeCommandBar(focus: true)
  }

  // MARK: Preconnect

  /// Chrome's omnibox preconnects its default match while you type (only searches by default), so DNS, connect and TLS
  /// are done by Enter. The bar's top row does the same when it's a search, a page or a typed address (`ac_preconnect`,
  /// gated on network prediction as Chrome's is); never in a private window, as Chrome has no loading predictor there.
  private func preconnect(to row: Suggestion?) {
    guard !isPrivate, let row else { return }
    let address: String
    switch row.kind {
    case .url(let url), .search(let url), .history(let url), .bookmark(let url): address = url
    default: return
    }
    guard var parts = URLComponents(string: address), let scheme = parts.scheme?.lowercased(),
      scheme == "http" || scheme == "https", let host = parts.host, !host.isEmpty
    else { return }
    parts.user = nil
    parts.password = nil
    parts.path = "/"
    parts.query = nil
    parts.fragment = nil
    guard let origin = parts.string, preconnected.insert(origin).inserted else { return }
    EngineCalls.call("ac_preconnect", profile: profile, args: ["url": origin]) { [weak self] reply in
      guard let self, Self.logsState else { return }
      self.preconnects.append(["origin": origin, "started": reply?["started"] as? Bool ?? NSNull()])
      self.logState("preconnect")
    }
  }
}
