import AppKit

extension BrowserWindowController {
  // MARK: Spaces

  /// The shown Space's Light or Dark (Auto follows Ray's setting); a private window stays dark.
  func applySpaceMode() {
    guard !isPrivate else { return }
    switch state.current.mode {
    case "light": window.appearance = NSAppearance(named: .aqua)
    case "dark": window.appearance = NSAppearance(named: .darkAqua)
    default: window.appearance = nil
    }
  }

  var currentSpaceIndex: Int { state.spaces.firstIndex { $0 === state.current } ?? 0 }

  func startSpaces() {
    guard !isPrivate else { return }
    themeBackdrop.layer?.backgroundColor = nil
    SpaceLook.apply(state.current)
    applySpaceMode()
    // The profiles of other Spaces load now, so going there is instant; the shown Space's before its tab opens.
    for directory in Set(state.spaces.compactMap(\.profile)) { withProfile(directory) { _ in } }
    if let directory = state.current.profile {
      withProfile(directory) { [weak self] loaded in
        guard let self, let loaded, self.state.current.profile == directory else { return }
        self.profile = loaded
        self.coreWindow.activeProfile = loaded
      }
    }
  }

  @objc func spaceLookChanged() {
    guard !isPrivate else { return }
    let color = SpaceLook.background
    themeBackdrop.layer.map { layer in
      var resolved = color.cgColor
      themeBackdrop.effectiveAppearance.performAsCurrentDrawingAppearance { resolved = color.cgColor }
      let old = layer.presentation()?.backgroundColor ?? layer.backgroundColor
      if spaceLookAnimates, let old, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        let fade = CABasicAnimation(keyPath: "backgroundColor")
        fade.fromValue = old
        fade.toValue = resolved
        fade.duration = 0.1
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "spaceColor")
      }
      layer.backgroundColor = resolved
    }
    spaceLookAnimates = false
    window.backgroundColor = color
    floating.needsDisplay = true
    spaceEditor?.needsDisplay = true
    logState("spaceLook")
  }

  func refreshBackdrop() {
    guard !isPrivate else { return }
    spaceLookChanged()
  }

  func sidebarSpace(_ space: Space) -> SidebarSpace {
    SidebarSpace(id: space.id, name: space.name, icon: SpaceIcon.image(for: space, size: 15),
                 template: space.icon?.hasPrefix("sf:") == true)
  }

  func coreProfile(for entry: SidebarEntry) -> RayCoreProfile {
    guard !isPrivate, let directory = state.profileDirectory(of: entry) else { return isPrivate ? profile : mainProfile }
    return spaceProfiles[directory] ?? mainProfile
  }

  func coreProfile(of space: Space) -> RayCoreProfile? {
    guard let directory = space.profile else { return mainProfile }
    return spaceProfiles[directory]
  }

  func withProfile(_ directory: String, _ done: @escaping (RayCoreProfile?) -> Void) {
    if let loaded = spaceProfiles[directory] { return done(loaded) }
    if loadingProfiles[directory] != nil {
      loadingProfiles[directory]?.append(done)
      return
    }
    loadingProfiles[directory] = [done]
    guard let engine = RayCoreEngine.shared else {
      loadingProfiles[directory] = nil
      return done(nil)
    }
    engine.loadProfile(directory) { [weak self] loaded in
      DispatchQueue.main.async {
        guard let self else { return }
        if let loaded {
          self.spaceProfiles[directory] = loaded
          self.downloads.watch(loaded)
          PasswordPrompts.followSetting(on: loaded)
        }
        let waiting = self.loadingProfiles.removeValue(forKey: directory) ?? []
        waiting.forEach { $0(loaded) }
        self.logState("spaceProfile")
      }
    }
  }

  /// Makes a Space the one on screen without choosing its tab; with its profile not loaded yet, does it once it is
  /// and calls `then` (false: not switched yet).
  @discardableResult
  func enterSpace(_ space: Space, then: @escaping () -> Void) -> Bool {
    guard !isPrivate, state.spaces.contains(where: { $0 === space }) else { return false }
    if let directory = space.profile, spaceProfiles[directory] == nil {
      withProfile(directory) { [weak self, weak space] loaded in
        guard let self, let space, loaded != nil, self.state.spaces.contains(where: { $0 === space }) else { return }
        self.enterSpace(space, then: then)
        then()
      }
      return false
    }
    guard space !== state.current else { return true }
    // The Space form belongs to the Space on screen: leaving it keeps what's there (Done).
    if spaceEditor != nil { finishSpaceEditor(keep: true) }
    sidebar.endInteractionsForSpaceSwitch()
    if let left = activeEntry { tabPictures.capture(left) }
    state.currentSpaceID = space.id
    profile = coreProfile(of: space) ?? mainProfile
    coreWindow.activeProfile = profile
    closeCommandBar(focus: false)
    panels.close()
    tabSwitcher.cancel("space")
    spaceSwitches += 1
    spaceLookAnimates = true
    SpaceLook.apply(space)
    applySpaceMode()
    return true
  }

  /// Goes to a Space and shows the tab it was on (none: nothing, as for an empty Space).
  func switchSpace(to space: Space) {
    guard !isPrivate, space !== state.current else { return }
    if enterSpace(space, then: { [weak self] in self?.showSpaceTab() }) { showSpaceTab() }
  }

  private func showSpaceTab() {
    let space = state.current
    let shown = state.shownEntries
    let remembered = space.activeEntryID.flatMap { id in shown.first { $0.id == id && !$0.isFolder } }
    space.activeEntryID = nil
    // Never a pinned tab it wasn't on (an empty Space opened its first pin): a Space with no tab to come back to shows
    // nothing until you pick one.
    if let entry = remembered ?? space.today.first(where: { !$0.isFolder }) {
      select(entry)
    } else {
      pages.showNothing()
      changed("space")
    }
  }

  func switchSpace(number: Int) {
    guard !isPrivate, !state.spaces.isEmpty else { return }
    let index = number >= 9 ? state.spaces.count - 1 : number - 1
    guard state.spaces.indices.contains(index) else { return }
    switchSpace(to: state.spaces[index])
  }

  /// ⌥⌘→ / ⌥⌘←: the next or previous Space, stopping at the ends.
  func cycleSpace(by step: Int) {
    let index = currentSpaceIndex + step
    guard state.spaces.indices.contains(index) else { return }
    switchSpace(to: state.spaces[index])
  }

  var hasSpaces: Bool { !isPrivate }
  var spaceCount: Int { state.spaces.count }

  func sidebar(_ sidebar: SidebarView, selectSpace index: Int) {
    guard state.spaces.indices.contains(index) else { return }
    switchSpace(to: state.spaces[index])
  }

  func sidebarNewSpace(_ sidebar: SidebarView) { newSpace() }

  func sidebarSpaceLists(_ sidebar: SidebarView, index: Int) -> SidebarSpaceLists? {
    guard state.spaces.indices.contains(index) else { return nil }
    let space = state.spaces[index]
    let favorites = state.favorites(profile: space.profile)
    let active = space.activeEntryID.flatMap { id in (favorites + space.pinned + space.today).first { $0.id == id } }
    return SidebarSpaceLists(space: sidebarSpace(space), favorites: favorites, pinned: space.pinned, today: space.today,
                             active: active)
  }

  func sidebar(_ sidebar: SidebarView, slideFrom from: Int, to: Int, progress: CGFloat) {
    guard state.spaces.indices.contains(from), state.spaces.indices.contains(to), let layer = themeBackdrop.layer else { return }
    var a: CGColor?, b: CGColor?
    themeBackdrop.effectiveAppearance.performAsCurrentDrawingAppearance {
      a = SpaceLook.windowColor(state.spaces[from].color, strength: state.spaces[from].strength).cgColor
    }
    // The incoming Space's colour as it will look: in its own Light or Dark when it has one.
    let incoming = state.spaces[to]
    let look = incoming.mode.map { NSAppearance(named: $0 == "dark" ? .darkAqua : .aqua) } ?? themeBackdrop.effectiveAppearance
    (look ?? themeBackdrop.effectiveAppearance).performAsCurrentDrawingAppearance {
      b = SpaceLook.windowColor(incoming.color, strength: incoming.strength).cgColor
    }
    guard let a, let b, let mixed = SpaceLook.blend(a, b, progress) else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.removeAnimation(forKey: "spaceColor")
    layer.backgroundColor = mixed
    CATransaction.commit()
  }

  func sidebarSpaceMenu(_ sidebar: SidebarView, index: Int) -> NSMenu? {
    guard state.spaces.indices.contains(index) else { return nil }
    let space = state.spaces[index]
    let menu = NSMenu()
    menu.autoenablesItems = false
    func add(_ title: String, _ action: String, enabled: Bool = true) {
      let item = NSMenuItem(title: title, action: #selector(spaceMenuAction(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = [action, space.id.uuidString]
      item.isEnabled = enabled
      menu.addItem(item)
    }
    add("Edit Space…", "edit")
    menu.addItem(.separator())
    add("Move Left", "left", enabled: index > 0)
    add("Move Right", "right", enabled: index < state.spaces.count - 1)
    menu.addItem(.separator())
    add("New Space…", "new")
    add("Delete Space…", "delete", enabled: state.spaces.count > 1)
    return menu
  }

  @objc private func spaceMenuAction(_ item: NSMenuItem) {
    guard let parts = item.representedObject as? [String], parts.count == 2, let id = UUID(uuidString: parts[1]),
          let space = state.space(id: id) else { return }
    spaceAction(parts[0], space)
  }

  @discardableResult
  func spaceAction(_ action: String, _ space: Space) -> Bool {
    switch action {
    case "edit": editSpace(space)
    case "left", "right":
      guard let index = state.spaces.firstIndex(where: { $0 === space }) else { return false }
      let to = index + (action == "left" ? -1 : 1)
      guard state.spaces.indices.contains(to) else { return false }
      state.spaces.swapAt(index, to)
      changed("spaceMoved")
    case "new": newSpace()
    case "delete": askDeleteSpace(space)
    default: return false
    }
    return true
  }

  // MARK: Space editor

  /// New Space: a Space made at once and gone to, its sidebar the form; Cancel takes it away again.
  func newSpace() {
    guard !isPrivate, spaceEditor == nil else { return }
    let previous = state.current.id
    let used = Set(state.spaces.compactMap(\.color))
    let pick = SpaceTheme.windows.indices.first { !used.contains(SpaceTheme.windows[$0]) } ?? state.spaces.count % SpaceTheme.windows.count
    let space = Space(name: "New Space")
    space.color = SpaceTheme.windows[pick]
    space.accent = SpaceTheme.accents[pick]
    space.profile = state.current.profile
    state.spaces.append(space)
    switchSpace(to: space)
    let draft = SpaceDraft(name: "", icon: nil, color: space.color, accent: space.accent, profile: space.profile,
                           mode: space.mode, strength: space.strength)
    showSpaceEditor(space, draft: draft, original: draft, isNew: true, previous: previous)
  }

  func editSpace(_ space: Space) {
    guard !isPrivate, spaceEditor == nil else { return }
    if space !== state.current { switchSpace(to: space) }
    let draft = SpaceDraft(name: space.name, icon: space.icon, color: space.color, accent: space.accent, profile: space.profile,
                           mode: space.mode, strength: space.strength)
    showSpaceEditor(space, draft: draft, original: draft, isNew: false, previous: nil)
  }

  func profileChoices() -> [SpaceProfileChoice] {
    state.tidyProfiles()
    return state.profiles.map { SpaceProfileChoice(directory: $0.directory, title: $0.name) }
  }

  private func showSpaceEditor(_ space: Space, draft: SpaceDraft, original: SpaceDraft, isNew: Bool, previous: UUID?) {
    let editor = SpaceCreateView(draft: draft, isNew: isNew, profiles: profileChoices())
    spaceEditor = editor
    spaceEditing = (space, original, previous)
    editor.onChange = { [weak self, weak space] draft in
      guard let self, let space else { return }
      self.preview(draft, on: space)
    }
    editor.onFinish = { [weak self] keep in self?.finishSpaceEditor(keep: keep) }
    editor.onIcon = { [weak self] button in self?.openSpaceIconPicker(from: button) }
    editor.onTheme = { [weak self] row in self?.openSpaceTheme(from: row) }
    editor.onNewProfile = { [weak self] in self?.openNewProfileCard() }
    editor.onDelete = { [weak self, weak space] in
      guard let self, let space else { return }
      self.finishSpaceEditor(keep: true)
      self.askDeleteSpace(space)
    }
    // A hidden sidebar comes out for it (the form lives in the sidebar).
    if state.sidebarHidden, !peeking { beginPeek() }
    sidebar.spaceForm = editor
    editor.focusName()
    logState("spaceEditor")
  }

  private func openSpaceIconPicker(from button: NSView) {
    guard let editor = spaceEditor else { return }
    let picker = SpaceIconPicker(chosen: editor.draft.icon)
    picker.onPick = { [weak self] icon in
      self?.spaceEditor?.update { $0.icon = icon }
      self?.spaceSubPanel?.close()
    }
    spaceSubPanel = panels.open(PanelSpec(
      name: "spaceIcon", content: picker, anchor: PanelAnchor(rect: { [weak self, weak button] in
        guard let self, let button, button.window != nil else { return .zero }
        return button.convert(button.bounds, to: self.root)
      }, below: true, align: .leading, button: button), closesOn: [.outsideClick, .escape, .windowInactive],
      overSidebar: true))
    logState("spaceEditor")
  }

  private func openSpaceTheme(from row: NSView) {
    guard let editor = spaceEditor else { return }
    let draft = editor.draft
    let theme = SpaceThemePanel(mode: draft.mode, color: draft.color, strength: draft.strength, accent: draft.accent)
    theme.onChange = { [weak self] mode, color, strength, accent in
      self?.spaceEditor?.update {
        $0.mode = mode
        $0.color = color
        $0.strength = strength
        $0.accent = accent
      }
    }
    spaceSubPanel = panels.open(PanelSpec(
      name: "spaceTheme", content: theme, anchor: PanelAnchor(rect: { [weak self, weak row] in
        guard let self, let row, row.window != nil else { return .zero }
        // Just right of the sidebar, level with the row.
        let frame = row.convert(row.bounds, to: self.root)
        let edge = self.sidebar.convert(self.sidebar.bounds, to: self.root).maxX
        return NSRect(x: edge, y: frame.minY, width: 1, height: frame.height)
      }, below: true, align: .leading, button: row), closesOn: [.outsideClick, .escape, .windowInactive],
      overSidebar: true))
    spaceTheme = theme
    logState("spaceEditor")
  }

  func openNewProfileCard() {
    let card = NewProfileCard(frame: .zero)
    card.onFinish = { [weak self] name in
      guard let self else { return }
      self.spaceSubPanel?.close()
      guard let name else { return }
      let directory = Space.newProfileDirectory()
      self.state.profiles.append(ProfileInfo(directory: directory, name: name, color: self.spaceEditor?.draft.color))
      self.spaceEditor?.useProfile(directory, choices: self.profileChoices())
    }
    spaceSubPanel = panels.open(PanelSpec(name: "newProfile", content: card, anchor: questionAnchor,
                                          closesOn: [.escape, .windowInactive], asks: true))
    newProfileCard = card
    card.focus()
    logState("spaceEditor")
  }

  func preview(_ draft: SpaceDraft, on space: Space) {
    space.name = Space.name(from: draft.name) ?? (spaceEditing?.original.name.isEmpty == false ? spaceEditing!.original.name : "New Space")
    space.icon = draft.icon
    space.color = draft.color
    space.accent = draft.accent
    space.mode = draft.mode
    space.strength = draft.strength
    if space === state.current {
      SpaceLook.apply(space)
      applySpaceMode()
    }
    reloadSidebar()
    logState("spaceEditor")
  }

  private func finishSpaceEditor(keep: Bool) {
    guard let editor = spaceEditor, let editing = spaceEditing else { return }
    spaceEditor = nil
    spaceEditing = nil
    spaceSubPanel?.close()
    spaceSubPanel = nil
    spaceTheme = nil
    newProfileCard = nil
    sidebar.spaceForm = nil
    let space = editing.space
    if keep {
      let draft = editor.draft
      preview(draft, on: space)
      if draft.profile != editing.original.profile {
        changeProfile(of: space, to: draft.profile == SpaceDraft.newProfile ? Space.newProfileDirectory() : draft.profile)
      }
      if editor.isNew { SpacePop.play(draft.icon ?? String(space.name.prefix(1)), in: sidebar) }
    } else if editor.isNew {
      // A new Space cancelled is gone, with nothing in it yet; back to the Space you were on.
      let back = editing.previous.flatMap(state.space(id:)) ?? state.spaces.first { $0 !== space }
      if let back { switchSpace(to: back) }
      // Tabs opened while the form was up go to Recently Closed, never left running with no row.
      if (space.pinned + space.today).contains(where: { !$0.isFolder }), state.spaces.count > 1 {
        deleteSpace(space)
      } else {
        state.spaces.removeAll { $0 === space }
      }
    } else {
      preview(editing.original, on: space)
    }
    changed(keep ? "spaceSaved" : "spaceCancelled")
    if let tab = activeTab { focusPage(tab) }
  }

  /// A Space onto another profile: its open tabs close (a tab can't change profile) and reopen there when used;
  /// favorites become that profile's.
  func changeProfile(of space: Space, to directory: String?) {
    // A new profile is named after the Space that made it.
    if let directory, state.profileInfo(directory) == nil {
      state.profiles.append(ProfileInfo(directory: directory, name: ProfileInfo.name(from: space.name) ?? "Profile",
                                        color: space.color))
    }
    for entry in space.pinned + space.today where entry.isLive {
      entry.remember()
      keepOnRemove.insert(entry.id)
      entry.tab?.close()
    }
    space.profile = directory
    guard let directory else {
      if space === state.current {
        profile = mainProfile
        coreWindow.activeProfile = mainProfile
      }
      return
    }
    withProfile(directory) { [weak self, weak space] loaded in
      guard let self, let space, let loaded, space === self.state.current else { return }
      self.profile = loaded
      self.coreWindow.activeProfile = loaded
      self.changed("spaceProfile")
    }
  }

  // MARK: Deleting a Space

  func askDeleteSpace(_ space: Space) {
    guard !isPrivate, state.spaces.count > 1, spaceQuestion == nil else { return }
    if spaceEditing?.space === space { finishSpaceEditor(keep: true) }
    let tabs = (space.pinned + space.today).filter { !$0.isFolder }.count
    let title = "Delete “\(space.name)”?"
    let message = tabs == 0 ? "" : "Its \(tabs == 1 ? "tab closes" : "\(tabs) tabs close"). ⇧⌘T brings them back."
    var close: (() -> Void)?
    let question = PanelQuestion(title: title, message: message, answers: [("Cancel", false, false), ("Delete", false, true)],
                                 wait: 0.5) { [weak self, weak space] index in
      close?()
      guard let self else { return }
      self.spaceQuestion = nil
      self.lastSpaceQuestion?["answer"] = index == 1 ? "delete" : "cancel"
      if index == 1, let space { self.deleteSpace(space) }
      self.logState("spaceQuestion")
    }
    spaceQuestion = question
    lastSpaceQuestion = ["title": title, "message": message, "answer": NSNull()]
    let handle = panels.open(PanelSpec(
      name: "deleteSpace", content: question, anchor: questionAnchor, closesOn: [.escape, .windowInactive], asks: true,
      onClose: { [weak self] in
        self?.spaceQuestion = nil
        self?.logState("spaceQuestion")
      }))
    close = { handle.close() }
    logState("spaceQuestion")
  }

  /// Gone, with its tabs in Recently Closed (one batch: ⇧⌘T brings them all back, into the Space you're on).
  func deleteSpace(_ space: Space) {
    guard state.spaces.count > 1, state.spaces.contains(where: { $0 === space }) else { return }
    // An edit like any other: ⌘Z brings the Space back, its pinned tabs and its Today (unloaded).
    sidebarUndo.edit("Delete Space", state: state) { deleteSpaceNow(space) }
    changed("spaceDeleted")
  }

  private func deleteSpaceNow(_ space: Space) {
    guard state.spaces.count > 1, let index = state.spaces.firstIndex(where: { $0 === space }) else { return }
    if spaceEditing?.space === space { finishSpaceEditor(keep: true) }
    if space === state.current {
      // A neighbour whose profile is loaded, so the switch happens now, before this Space goes.
      let neighbour = state.spaces[index > 0 ? index - 1 : index + 1]
      let ready = { (other: Space) in other !== space && (other.profile == nil || self.spaceProfiles[other.profile!] != nil) }
      let target = ready(neighbour) ? neighbour : state.spaces.first(where: ready) ?? neighbour
      switchSpace(to: target)
      if state.current === space {
        state.currentSpaceID = target.id
        showSpaceTab()
      }
    }
    let batch = UUID()
    let entries = (space.pinned + space.today).filter { !$0.isFolder }
    for entry in entries.reversed() {
      // Live tabs keep their back/forward history for ⇧⌘T, as a closed tab's does.
      var key: String?
      if let tab = entry.tab, !(tab.profile?.offTheRecord ?? false) {
        let tag = "ray-closed-" + UUID().uuidString
        EngineCalls.call("ac_tab_restore_tag", profile: coreProfile(for: entry), args: ["tab": Int(tab.tabId), "key": tag]) { _ in }
        key = tag
      }
      rememberClosed(entry, key: key, favicon: entry.tab?.favicon, batch: batch)
    }
    state.spaces.removeAll { $0 === space }
    for entry in entries where entry.isLive {
      guard let tab = entry.tab else { continue }
      pages.detach(tab)
      if tab.delegate === self { tab.delegate = nil }
      entry.tab = nil
      tab.close()
    }
    sidebar.animateNextChange()
  }

  // MARK: Move to Space

  /// Move to › a Space: a tab or Today folder to the top of its Today, a pinned tab or folder to the end of its pinned.
  /// Across profiles an open tab closes first (it can't change profile) and opens there on its next use.
  func move(_ entry: SidebarEntry, toSpace id: UUID) {
    guard let target = state.space(id: id), let from = state.space(of: entry), from !== target else { return }
    let block = state.block(of: entry)
    let wasToday = from.today.contains { $0 === entry }
    let wasActive = block.contains { $0.id == from.activeEntryID }
    let next = wasActive && from === state.current ? successor(closing: entry) : nil
    if target.profile != from.profile {
      for item in block where item.isLive {
        item.remember()
        keepOnRemove.insert(item.id)
        item.tab?.close()
      }
    }
    from.pinned.removeAll { item in block.contains { $0 === item } }
    from.today.removeAll { item in block.contains { $0 === item } }
    entry.parentID = nil
    if wasToday {
      target.today.insert(contentsOf: block, at: 0)
    } else {
      target.pinned.append(contentsOf: block)
    }
    state.normalizePinned()
    if wasActive {
      from.activeEntryID = nil
      if from === state.current {
        if let next, !block.contains(where: { $0 === next }) { select(next) } else { pages.showNothing() }
      }
    }
    sidebar.animateNextChange()
    changed("movedToSpace")
  }

  /// Open in ‹Space› for a page that can't move there (another profile): a new tab at the top of its Today, shown.
  func openInSpace(_ url: String, _ space: Space) {
    let entry = SidebarEntry(kind: .today, url: url)
    space.today.insert(entry, at: 0)
    select(entry)
    if state.entry(id: entry.id) == nil { return }
    changed("insert")
  }

  // MARK: Spaces in Settings

  func applyFromSettings(_ draft: SpaceDraft, to space: Space) {
    guard !isPrivate, state.spaces.contains(where: { $0 === space }) else { return }
    if let name = Space.name(from: draft.name) { space.name = name }
    space.icon = draft.icon
    space.color = draft.color
    space.accent = draft.accent
    if draft.profile != space.profile {
      changeProfile(of: space, to: draft.profile == SpaceDraft.newProfile ? Space.newProfileDirectory() : draft.profile)
    }
    if space === state.current {
      SpaceLook.apply(space)
      applySpaceMode()
    }
    changed("spaceSettings")
  }

  func addSpaceFromSettings(profile directory: String? = nil) -> Space? {
    guard !isPrivate else { return nil }
    let used = Set(state.spaces.compactMap(\.color))
    let pick = SpaceTheme.windows.indices.first { !used.contains(SpaceTheme.windows[$0]) } ?? state.spaces.count % SpaceTheme.windows.count
    let space = Space(name: "New Space")
    space.color = SpaceTheme.windows[pick]
    space.profile = directory
    if let directory { withProfile(directory) { _ in } }
    state.spaces.append(space)
    changed("spaceAdded")
    return space
  }

  // MARK: Profiles

  /// Settings' New Profile…: a profile with a Space of its own (a profile lives while a Space uses it), named "New Profile"
  /// until renamed.
  func addProfileFromSettings() -> String? {
    guard !isPrivate else { return nil }
    let directory = Space.newProfileDirectory()
    state.profiles.append(ProfileInfo(directory: directory, name: "New Profile"))
    guard addSpaceFromSettings(profile: directory) != nil else { return nil }
    return directory
  }

  func loadedProfile(_ directory: String?) -> RayCoreProfile? {
    guard let directory else { return mainProfile }
    return spaceProfiles[directory]
  }

  func loadProfile(_ directory: String?, _ done: @escaping (RayCoreProfile?) -> Void) {
    guard let directory else { return done(mainProfile) }
    withProfile(directory, done)
  }

  func renameProfile(_ directory: String?, to text: String) {
    guard let name = ProfileInfo.name(from: text), let index = state.profiles.firstIndex(where: { $0.directory == directory })
    else { return }
    state.profiles[index].name = name
    changed("profileRenamed")
  }

  func setProfileColor(_ directory: String?, _ hex: String?) {
    guard let index = state.profiles.firstIndex(where: { $0.directory == directory }) else { return }
    state.profiles[index].color = hex.flatMap(Space.validHex)
    changed("profileColor")
  }

  /// Settings › Spaces' Delete Profile…: the profile's data goes from disk (cookies, history, passwords, autofill,
  /// extensions, favorites); its Spaces stay, on Default, their open tabs closed (they open there, signed out, on next
  /// use). Default can't go.
  func deleteProfile(_ directory: String) {
    guard !isPrivate, state.profileInfo(directory) != nil else { return }
    for space in state.spaces(on: directory) { changeProfile(of: space, to: nil) }
    for entry in state.favorites(profile: directory) where entry.isLive { entry.tab?.close() }
    state.profileFavorites[directory] = nil
    state.profiles.removeAll { $0.directory == directory }
    // The engine deletes a profile it has loaded (one not loaded this run is loaded first).
    withProfile(directory) { [weak self] loaded in
      guard let self else { return }
      self.spaceProfiles[directory] = nil
      guard let loaded, let engine = RayCoreEngine.shared else {
        self.deletedProfiles.append(["directory": directory, "deleted": false])
        return
      }
      engine.delete(loaded) { [weak self] deleted in
        DispatchQueue.main.async {
          self?.deletedProfiles.append(["directory": directory, "deleted": deleted])
          self?.logState("profileDeleted")
        }
      }
    }
    if profile.offTheRecord == false, state.current.profile == nil {
      profile = mainProfile
      coreWindow.activeProfile = mainProfile
    }
    changed("profileDeleted")
  }

  /// The Ray profile an imported browser's profile goes into: Arc's Default is Ray's Default, any other Arc profile one
  /// of Ray's own, named after it and found again on the next import (`ProfileInfo.source`).
  func importProfile(source key: String, name: String, _ done: @escaping (_ directory: String?, RayCoreProfile?) -> Void) {
    guard !isPrivate else { return done(nil, profile) }
    let directory: String
    if let known = state.profiles.first(where: { $0.source == key })?.directory {
      directory = known
    } else {
      directory = Space.newProfileDirectory()
      let used = Set(state.profiles.map(\.name))
      var title = ProfileInfo.name(from: name) ?? "Imported"
      if used.contains(title) { title = ProfileInfo.name(from: "\(title) (Arc)") ?? title }
      state.profiles.append(ProfileInfo(directory: directory, name: title, source: key))
      store.save(state)
    }
    withProfile(directory) { loaded in done(loaded == nil ? nil : directory, loaded) }
  }

  var profilesDebug: [[String: Any]] {
    state.profiles.map {
      ["directory": $0.directory ?? NSNull(), "name": $0.name, "color": $0.color ?? NSNull(), "source": $0.source ?? NSNull(),
       "spaces": state.spaces(on: $0.directory).map(\.name), "loaded": $0.directory.map { spaceProfiles[$0] != nil } ?? true]
    }
  }
}
