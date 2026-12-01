import AppKit

extension BrowserWindowController {
  // MARK: Arc import

  /// File › Import from Arc…: Arc's favorites, and its pinned tabs and folders. Asks first; tabs come in closed and open when
  /// clicked.
  func importFromArc() {
    guard arcPrompt == nil else { return }
    let alert = NSAlert()
    guard let arc = ArcImport.load() else {
      alert.messageText = "Arc's sidebar wasn't found"
      alert.informativeText = "Stingray looks for it in ~/Library/Application Support/Arc."
      alert.beginSheetModal(for: window)
      return
    }
    let counts = arc.counts
    alert.messageText = "Import from Arc?"
    let spaces = arc.spaces.map(\.name).joined(separator: ", ")
    alert.informativeText = "\(counts.favorites) favorites and \(counts.tabs) pinned tabs in \(counts.folders) folders"
      + (spaces.isEmpty ? "" : ", from \(spaces)") + ". They come in closed and open when you click them; "
      + "anything already in Stingray isn't added twice. Arc's unpinned tabs stay behind."
    alert.addButton(withTitle: "Import")
    alert.addButton(withTitle: "Cancel")
    arcPrompt = (alert, arc)
    logState("arcImport")
    alert.beginSheetModal(for: window) { [weak self] response in
      guard let self else { return }
      self.arcPrompt = nil
      if response == .alertFirstButtonReturn { self.apply(arc) } else { self.logState("arcImport") }
    }
  }

  func apply(_ arc: ArcImport) {
    let pinned = arc.spaces.count == 1
      ? arc.spaces[0].pinned : arc.spaces.map { ArcImport.Node.folder(title: $0.name, children: $0.pinned) }
    addImported(favorites: arc.favorites, pinned: pinned, today: [], event: "arcImport")
  }

  var arcImportShown: [String: Any]? {
    arcPrompt.map { ["favorites": $0.data.counts.favorites, "tabs": $0.data.counts.tabs, "folders": $0.data.counts.folders] }
  }

  func answerArcImport(_ accept: Bool) -> Bool {
    guard let arcPrompt else { return false }
    arcPrompt.alert.buttons[accept ? 0 : 1].performClick(nil)
    return true
  }

  // MARK: Browser import

  /// Adds imported sidebar items: favorites, pinned tabs and folders, and Today's tabs, all closed until clicked.
  /// Nothing already in the sidebar comes in twice, and a folder with nothing new inside is left out. Returns how many
  /// tabs of each kind came in, and how many were already there (folders not counted).
  @discardableResult
  func addImported(
    favorites: [ArcImport.Node], pinned: [ArcImport.Node], today: [ArcImport.Node], spaces imported: [ImportedSpace] = [],
    profile directory: String? = nil, event: String = "import"
  ) -> SidebarImportCounts {
    // Another profile's import knows only that profile's favorites and Spaces.
    let other = directory != nil && !isPrivate
    var known = Set((other ? state.favorites(profile: directory) + state.spaces(on: directory).flatMap { $0.pinned + $0.today }
                     : state.allEntries).filter { !$0.isFolder }.map { $0.pinnedURL ?? $0.url })
    var counts = SidebarImportCounts()
    func tabs(_ nodes: [ArcImport.Node]) -> [(url: String, title: String, name: String?)] {
      nodes.flatMap { node -> [(url: String, title: String, name: String?)] in
        switch node {
        case .tab(let url, let title, let name): [(url, title, name)]
        case .folder(_, let children): tabs(children)
        }
      }
    }
    // The other browser's own name for a tab stays its name here; the page's title stays its title.
    func entry(_ kind: SidebarEntry.Kind, _ url: String, _ title: String, _ name: String?) -> SidebarEntry {
      let entry = SidebarEntry(kind: kind, url: url, title: title)
      entry.customTitle = name.flatMap(SidebarEntry.name(from:)).flatMap { $0 == title ? nil : $0 }
      return entry
    }
    for tab in tabs(favorites) {
      guard known.insert(tab.url).inserted else { counts.alreadyFavorites += 1; continue }
      if other {
        state.setFavorites(state.favorites(profile: directory) + [entry(.favorite, tab.url, tab.title, tab.name)], profile: directory)
      } else {
        state.favorites.append(entry(.favorite, tab.url, tab.title, tab.name))
      }
      counts.favorites += 1
    }
    var added: [SidebarEntry] = []
    func add(_ nodes: [ArcImport.Node], in parent: UUID?) {
      for node in nodes {
        switch node {
        case .tab(let url, let title, let name):
          guard known.insert(url).inserted else { counts.alreadyPinned += 1; continue }
          let pinned = entry(.pinned, url, title, name)
          pinned.parentID = parent
          added.append(pinned)
          counts.pinned += 1
        case .folder(let title, let children):
          let folder = SidebarEntry.folder(title, in: parent)
          folder.isOpen = false
          added.append(folder)
          let before = added.count
          add(children, in: folder.id)
          if added.count == before { added.removeLast() }
        }
      }
    }
    add(pinned, in: nil)
    if !other { state.pinned += added }
    func addToday(_ nodes: [ArcImport.Node], to space: Space) {
      for tab in tabs(nodes) {
        guard known.insert(tab.url).inserted else { counts.alreadyToday += 1; continue }
        space.today.append(entry(.today, tab.url, tab.title, tab.name))
        counts.today += 1
      }
    }
    if !other { addToday(today, to: state.current) }
    // Each of the other browser's Spaces a Space here: the one of that name if there is one, else a new one (a private
    // window has none, so its Spaces' tabs join its lists).
    for space in imported {
      let target: Space
      if isPrivate {
        target = state.current
      } else if let same = state.spaces.first(where: { $0.name.lowercased() == space.name.lowercased() && $0.profile == directory }) {
        target = same
      } else if !other, state.spaces.count == 1, state.current.pinned.isEmpty, state.current.today.isEmpty, state.current.icon == nil,
                state.current.color == nil {
        // A first import into a new Ray: its first Space takes the empty one's place.
        target = state.current
        target.name = Space.name(from: space.name) ?? target.name
      } else {
        target = Space(name: Space.name(from: space.name) ?? "Imported")
        target.profile = isPrivate ? nil : directory
        state.spaces.append(target)
      }
      // Each Space keeps its own pins: a page pinned in two of the other browser's Spaces is pinned in both here.
      known = Set((state.allFavorites + target.pinned + target.today).filter { !$0.isFolder }.map { $0.pinnedURL ?? $0.url })
      if target.icon == nil { target.icon = space.rayIcon }
      // Arc's theme as Ray's Window colour (its first gradient colour, else its mid tone). The accent stays the profile
      // colour, so the colour picked in the welcome after an import still shows.
      if target.color == nil,
         let hex = space.colors.lazy.compactMap(Space.validHex).first ?? space.color.flatMap(Space.validHex) {
        target.color = hex
      }
      added = []
      add(space.pinned, in: nil)
      target.pinned += added
      addToday(space.today, to: target)
    }
    state.normalizePinned()
    if !isPrivate {
      SpaceLook.apply(state.current)
      applySpaceMode()
    }
    changed(event)
    return counts
  }

  func noteImport(event: ImportEvent? = nil, summary: ImportSummary? = nil) {
    var log = importLog ?? [:]
    if event != nil, log["done"] as? Bool == true { log = [:] }
    var events = log["events"] as? [[String: Any]] ?? []
    switch event {
    case .started(let item): events.append(["started": item.rawValue])
    case .finished(let item, let count, let existing):
      events.append(["finished": item.rawValue, "count": count, "existing": existing])
    case .failed(let item, let reason): events.append(["failed": item.rawValue, "reason": reason])
    case nil: break
    }
    log["events"] = events
    log["done"] = summary != nil
    if let summary {
      log["imported"] = Dictionary(uniqueKeysWithValues: summary.imported.map { ($0.key.rawValue, $0.value) })
      log["existing"] = Dictionary(uniqueKeysWithValues: summary.existing.map { ($0.key.rawValue, $0.value) })
      log["failed"] = Dictionary(uniqueKeysWithValues: summary.failed.map { ($0.key.rawValue, $0.value) })
    }
    importLog = log
    logState("import")
  }

  // MARK: Onboarding

  /// The first run's welcome, or File › Import from Browser…: an overlay over the whole window, in the host view over
  /// the root. Panels close first; focus comes back to the page after.
  func showOnboarding(_ mode: OnboardingMode) {
    guard onboarding == nil, !isPrivate else { return }
    closeCommandBar(focus: false)
    panels.close()
    let host = coreWindow.hostView
    let view = OnboardingView(mode: mode, browser: self)
    view.frame = host.bounds
    view.autoresizingMask = [.width, .height]
    view.onChange = { [weak self] in self?.logState("onboarding") }
    view.onClose = { [weak self, weak view] in
      guard let self, self.onboarding === view else { return }
      self.onboarding = nil
      // An empty window after the welcome opens the command bar, as a new window does.
      if let tab = self.activeTab { self.focusPage(tab) } else if !self.isPrivate { self.beginNewTab() }
      self.logState("onboarding")
    }
    host.addSubview(view, positioned: .above, relativeTo: nil)
    onboarding = view
    view.present()
    logState("onboarding")
  }

  func snapshotOnboarding(to path: String) -> Bool {
    guard onboarding != nil else { return false }
    let view = coreWindow.hostView
    for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      let old = window.appearance
      window.appearance = NSAppearance(named: appearance)
      defer { window.appearance = old }
      view.layoutSubtreeIfNeeded()
      view.displayIfNeeded()
      guard let rep = view.displayedBitmap() else { return false }
      let image = NSImage(size: view.bounds.size)
      image.lockFocus()
      view.effectiveAppearance.performAsCurrentDrawingAppearance { SidebarColors.background.setFill() }
      NSRect(origin: .zero, size: view.bounds.size).fill()
      rep.draw(in: NSRect(origin: .zero, size: view.bounds.size))
      image.unlockFocus()
      guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
      else { return false }
      guard (try? png.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-\(name).png")))) != nil
      else { return false }
    }
    return true
  }
}
