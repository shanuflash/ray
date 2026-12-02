import AppKit

enum SidebarRowAction {
  case pin, unpin, addToFavorites, removeFromFavorites, backToPinned, close, unload
  /// An unloaded pinned tab's ×: the pin goes (Arc's; ⌘Z brings it back).
  case removePinned
  case toggleFolder, newFolder, newNestedFolder, renameFolder, removeFromFolder, deleteFolder
  case changeIcon, pinFolder, unpinFolder, newTabInFolder, closeFolderTabs
  case moveToFolder(UUID)
  case setColor(String?), setIcon(String?)
  /// A tab's link to the clipboard; a folder's, every tab's in it; several selected tabs', all of theirs.
  case copyLinks
  case shareFolder
  /// A copy right after it: a tab with its history (the engine's duplicate), a folder with everything inside it.
  case duplicate
  case toggleMute
  /// The share mark's click: stops the share the tab is in (shared or sharing).
  case stopSharing
  case moveToPinned, moveToToday
  case replacePinnedURL, editPinnedURL
  case setPinnedURL(String)
  /// Move to › a Space: to the top of that Space's Today (tabs) or the end of its pinned (pinned tabs, folders).
  case moveToSpace(UUID)
}

/// Where a dragged entry lands. Indexes count the section without the dragged entry (for a folder, without everything
/// inside it too); `pinned` and `today` also say which folder it lands in, `folder` drops into one (in either section) at
/// its end.
enum SidebarDropTarget: Equatable {
  case favorites(Int), pinned(Int, parent: UUID?), folder(UUID), today(Int, parent: UUID?)
}

protocol SidebarViewDelegate: AnyObject {
  func sidebar(_ sidebar: SidebarView, select entry: SidebarEntry)
  func sidebar(_ sidebar: SidebarView, perform action: SidebarRowAction, on entry: SidebarEntry)
  func sidebar(_ sidebar: SidebarView, move entry: SidebarEntry, to target: SidebarDropTarget)
  /// Several selected tabs: a menu action on all of them, or dragged together (`entries[0]` is the one held).
  func sidebar(_ sidebar: SidebarView, perform action: SidebarRowAction, onAll entries: [SidebarEntry])
  func sidebar(_ sidebar: SidebarView, move entries: [SidebarEntry], to target: SidebarDropTarget)
  /// ⌥-drag: a copy of the tab goes there and the tab stays.
  func sidebar(_ sidebar: SidebarView, duplicate entry: SidebarEntry, to target: SidebarDropTarget)
  /// Links, files or text dropped from a page, Finder or another app: tabs where they landed.
  func sidebar(_ sidebar: SidebarView, drop items: [SidebarDroppedItem], to target: SidebarDropTarget) -> Bool
  func sidebar(_ sidebar: SidebarView, rename entry: SidebarEntry, to title: String)
  /// A tab's own name, as typed in its row (empty: back to the page's title).
  func sidebar(_ sidebar: SidebarView, name entry: SidebarEntry, as name: String)
  func sidebarNewTab(_ sidebar: SidebarView)
  func sidebarSelectionChanged(_ sidebar: SidebarView)
  func sidebarOpenAddress(_ sidebar: SidebarView)
  func sidebarToggle(_ sidebar: SidebarView)
  func sidebarBack(_ sidebar: SidebarView)
  func sidebarHistoryInNewTab(_ sidebar: SidebarView, forward: Bool)
  func sidebarHistory(_ sidebar: SidebarView, forward: Bool, from button: HistoryButton)
  func sidebarForward(_ sidebar: SidebarView)
  func sidebarReload(_ sidebar: SidebarView)
  func sidebarIcon(for entry: SidebarEntry) -> NSImage?
  func sidebarSiteControls(_ sidebar: SidebarView)
  func sidebarDownloads(_ sidebar: SidebarView, anchor: NSView)
  /// Spaces: the footer's icons, its +, the Space's menu, and what a swipe shows on its way.
  func sidebar(_ sidebar: SidebarView, selectSpace index: Int)
  func sidebarNewSpace(_ sidebar: SidebarView)
  func sidebarSpaceMenu(_ sidebar: SidebarView, index: Int) -> NSMenu?
  func sidebarSpaceLists(_ sidebar: SidebarView, index: Int) -> SidebarSpaceLists?
  func sidebar(_ sidebar: SidebarView, slideFrom from: Int, to: Int, progress: CGFloat)
}

enum SidebarColors {
  static let background = NSColor.dynamic(light: NSColor(white: 0.9, alpha: 1), dark: NSColor(white: 0.075, alpha: 1))
  static let fill = NSColor.dynamic(light: NSColor(white: 0, alpha: 0.06), dark: NSColor(white: 1, alpha: 0.08))
  /// Laid over a favorites tile's own fill while the pointer is on it (the tile brightens, nothing moves).
  static let tileHover = NSColor.dynamic(light: NSColor(white: 0, alpha: 0.05), dark: NSColor(white: 1, alpha: 0.07))
  static let hover = NSColor.dynamic(light: NSColor(white: 0, alpha: 0.05), dark: NSColor(white: 1, alpha: 0.06))
  static let lightsIdle = NSColor.dynamic(light: NSColor(white: 0, alpha: 0.15), dark: NSColor(white: 1, alpha: 0.18))
  static let selected = NSColor.dynamic(light: NSColor(white: 1, alpha: 0.85), dark: NSColor(white: 1, alpha: 0.14))
  static let lifted = NSColor.dynamic(light: NSColor(white: 1, alpha: 1), dark: NSColor(white: 0.2, alpha: 1))
  static let privateBackground = NSColor(srgbRed: 0.105, green: 0.078, blue: 0.157, alpha: 1)
}

/// What a drop from elsewhere carries, as read from the pasteboard; the window controller checks each through
/// `AddressInput` before anything opens.
enum SidebarDroppedItem: Equatable {
  case link(String)
  case file(URL)
  case text(String)
}

final class SidebarView: NSView {
  static let width: CGFloat = 267
  static let rowHeight: CGFloat = 41
  static let foldDrop: CGFloat = 10
  static let inset: CGFloat = 8
  static let tileHeight: CGFloat = 46

  weak var delegate: SidebarViewDelegate?
  var trafficLightsCenterY: CGFloat = 20 { didSet { if oldValue != trafficLightsCenterY { needsLayout = true } } }
  var reservesTrafficLights = true { didSet { if oldValue != reservesTrafficLights { needsLayout = true } } }

  private let windowLights = WindowLights()
  let toggleButton = HoverIconButton.make("sidebar.left", label: "Hide Sidebar", size: 15)
  let backButton = HoverIconButton.make("arrow.left", label: "Back", size: 15, history: true)
  let forwardButton = HoverIconButton.make("arrow.right", label: "Forward", size: 15, history: true)
  private let reloadButton = HoverIconButton.make("arrow.clockwise", label: "Reload", size: 15)
  /// One button for Downloads and Bookmarks, so the Space icons sit centred between it and the +.
  let downloadsButton = HoverIconButton.make("archivebox", label: "Library", size: 15)
  private let privateBadge = PrivateBadge()
  /// Off: the top row has no sidebar button (⌘S still toggles the sidebar).
  var showsToggle = true {
    didSet {
      toggleButton.isHidden = !showsToggle
      needsLayout = true
    }
  }
  /// A private window: shows the Private badge next to the sidebar button.
  var isPrivate = false {
    didSet {
      privateBadge.isHidden = !isPrivate
      needsLayout = true
    }
  }
  let downloadsRing = CAShapeLayer()
  private let addressPill = AddressPill()
  let tilesView = FlippedView()
  let scrollView = SpaceSwipeScrollView()
  let content = FlippedView()
  private let separator = NSView()
  let newTabRow = SidebarRowView()
  let favoriteHint = DropHintView(symbol: "star", title: "Add to Favorites", inset: 0)
  let favoritesGlow = DropHintView(symbol: nil, title: "", inset: 0)
  let spaceHeader = SpaceHeaderView()
  let spaceDock = SpaceDockView()
  let newSpaceButton = HoverIconButton.make("plus", label: "New Space", size: 15)
  let slideView = SpaceSlide()

  var tiles: [FavoriteTileView] = []
  var pinnedRows: [SidebarRowView] = []
  var todayRows: [SidebarRowView] = []
  private(set) var favorites: [SidebarEntry] = []
  private(set) var pinned: [SidebarEntry] = []
  private(set) var today: [SidebarEntry] = []
  var active: SidebarEntry?
  var drag: SidebarDrag?
  var pendingShow: (() -> Void)?
  var landing: [UUID: NSRect] = [:]
  var folderOpen: [UUID: Bool] = [:]
  /// Set by `show` when a folder opened or closed; the next layout slides rows and fades its children.
  var foldPending = false
  /// Frames in which a fold was drawn part-way, and whether one is still running (test builds only).
  var foldSteps = 0
  var foldLink: CADisplayLink?
  var autoscroll: CADisplayLink?
  static let liftDistance: CGFloat = 4
  static let folderIndent: CGFloat = 16
  var pendingRename: UUID?
  /// A favorite being renamed: a lifted row under its tile holds the field (tiles have no title of their own).
  var tileEditor: (row: SidebarRowView, entry: SidebarEntry)?
  static let scrollEdge: CGFloat = 28

  var isDragging: Bool { drag?.lifted == true }
  var isRenaming: Bool { renameRows.contains { $0.0.isRenaming } }
  static var hapticTicks = 0

  /// How a tab's icon is drawn while its page isn't loaded (Settings › Fade icons of unloaded tabs), and whole otherwise.
  static func iconAlpha(for entry: SidebarEntry) -> CGFloat {
    !entry.isFolder && !entry.isLive && RaySettings.shared[.fadeUnloadedTabs] ? 0.45 : 1
  }

  enum Sound: String { case playing, muted }

  /// A tab's sound mark: while it plays (the engine counts it audible until 2 s after the sound stops, so a pause between
  /// songs doesn't flicker) and for as long as it's muted. None for unloaded or silent tabs.
  static func sound(for entry: SidebarEntry) -> Sound? {
    guard !entry.isFolder, entry.isLive, let tab = entry.tab, !tab.closed else { return nil }
    return tab.muted ? .muted : tab.audible ? .playing : nil
  }

  static func share(for entry: SidebarEntry) -> ShareMark? {
    guard !entry.isFolder, entry.isLive, let tab = entry.tab, !tab.closed else { return nil }
    return ScreenShares.shared.mark(for: tab)
  }

  override init(frame: NSRect) {
    super.init(frame: frame)
    // Nothing of the sidebar's draws past its edges: a Space switch moves the favorites and rows a whole width sideways.
    wantsLayer = true
    layer?.masksToBounds = true
    toggleButton.target = self
    toggleButton.action = #selector(toggle)
    backButton.target = self
    backButton.action = #selector(back)
    for (button, forward) in [(backButton, false), (forwardButton, true)] {
      (button as? HistoryButton)?.onHistory = { [weak self, weak button] in
        guard let self, let button = button as? HistoryButton else { return }
        self.delegate?.sidebarHistory(self, forward: forward, from: button)
      }
      (button as? HistoryButton)?.onNewTab = { [weak self] in
        guard let self else { return }
        self.delegate?.sidebarHistoryInNewTab(self, forward: forward)
      }
    }
    forwardButton.target = self
    forwardButton.action = #selector(forward)
    reloadButton.target = self
    reloadButton.action = #selector(reload)
    downloadsButton.target = self
    downloadsButton.action = #selector(showDownloads)
    downloadsRing.fillColor = nil
    downloadsRing.lineWidth = 2
    downloadsRing.lineCap = .round
    downloadsRing.strokeEnd = 0
    downloadsButton.wantsLayer = true
    downloadsButton.layer?.addSublayer(downloadsRing)
    [windowLights, toggleButton, downloadsButton, backButton, forwardButton, reloadButton, addressPill, tilesView, scrollView,
     slideView, spaceDock, newSpaceButton]
      .forEach(addSubview)
    slideView.isHidden = true
    newSpaceButton.target = self
    newSpaceButton.action = #selector(newSpace)
    spaceDock.onSelect = { [weak self] index in
      guard let self else { return }
      self.delegate?.sidebar(self, selectSpace: index)
    }
    spaceDock.menuProvider = { [weak self] index in
      guard let self else { return nil }
      return self.delegate?.sidebarSpaceMenu(self, index: index)
    }
    spaceHeader.menuProvider = { [weak self] in
      guard let self else { return nil }
      return self.delegate?.sidebarSpaceMenu(self, index: self.spaceIndex)
    }
    scrollView.onSwipe = { [weak self] event in self?.spaceSwipe(event) ?? false }
    privateBadge.isHidden = true
    registerForDraggedTypes(Self.droppedTypes)
    addSubview(privateBadge)

    addressPill.onClick = { [weak self] in
      guard let self else { return }
      self.delegate?.sidebarOpenAddress(self)
    }
    addressPill.onSiteControls = { [weak self] in
      guard let self else { return }
      self.delegate?.sidebarSiteControls(self)
    }

    scrollView.documentView = content
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.automaticallyAdjustsContentInsets = false
    scrollView.contentInsets = NSEdgeInsets()

    separator.wantsLayer = true
    content.addSubview(separator)
    content.addSubview(spaceHeader)

    newTabRow.showNewTab()
    newTabRow.onClick = { [weak self] _ in
      guard let self else { return }
      self.delegate?.sidebarNewTab(self)
    }
    content.addSubview(newTabRow)
    favoriteHint.isHidden = true
    tilesView.addSubview(favoriteHint)
    favoritesGlow.isHidden = true
    tilesView.addSubview(favoritesGlow, positioned: .below, relativeTo: nil)
    updateColors()
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateColors()
  }

  private func updateColors() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      separator.layer?.backgroundColor = NSColor.separatorColor.cgColor
    }
  }

  func show(favorites: [SidebarEntry], pinned: [SidebarEntry], today: [SidebarEntry], active: SidebarEntry?,
            space: SidebarSpace? = nil, spaces: [SidebarSpace] = [], spaceIndex: Int = 0) {
    if isDragging {
      pendingShow = { [weak self] in
        self?.show(favorites: favorites, pinned: pinned, today: today, active: active, space: space, spaces: spaces,
                   spaceIndex: spaceIndex)
      }
      return
    }
    pendingShow = nil
    let switching = space != nil && shownSpace != nil && space?.id != shownSpace?.id
    // A switch while the last one is still sliding (⌃1 ⌃2 quickly): that one lands first, so the list pictured leaving is
    // whole and in place, and this one slides too.
    if switching, !swipeLanded { settleSlideNow() }
    // Another Space's lists: picture the one leaving before its rows change, unless a swipe already showed this one.
    let leaving = switching && !swipeLanded && window != nil ? currentShot() : nil
    swipeLanded = false
    if switching { saveScroll(of: shownSpace) }
    if let space {
      shownSpace = space
      spaceHeader.show(space)
    }
    self.spaces = spaces
    self.spaceIndex = spaceIndex
    spaceDock.show(spaces, current: spaceIndex)
    showLists(favorites: favorites, pinned: pinned, today: today, active: active)
    if switching { restoreScroll(of: space) }
    if let leaving { slide(from: leaving, forward: spaceIndex > (previousSpaceIndex ?? spaceIndex)) }
    previousSpaceIndex = spaceIndex
  }

  func showLists(favorites: [SidebarEntry], pinned: [SidebarEntry], today: [SidebarEntry], active: SidebarEntry?) {
    let open = Dictionary((pinned + today).filter(\.isFolder).map { ($0.id, $0.isOpen ?? true) }, uniquingKeysWith: { first, _ in first })
    foldPending = foldPending || window != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      && open.contains { id, now in folderOpen[id].map { $0 != now } ?? false }
    folderOpen = open
    if active !== self.active, active != nil { revealsActive = true }
    self.favorites = favorites
    self.pinned = pinned
    self.today = today
    self.active = active
    selection.removeAll { entry in !(pinned + today).contains { $0 === entry } }
    if selection.count < 2 { selection = [] }
    tiles = reuse(tiles, count: favorites.count, in: tilesView) { FavoriteTileView() }
    pinnedRows = reuse(pinnedRows, count: pinned.count, in: content) { SidebarRowView() }
    todayRows = reuse(todayRows, count: today.count, in: content) { SidebarRowView() }
    for (tile, entry) in zip(tiles, favorites) {
      tile.show(entry, icon: delegate?.sidebarIcon(for: entry), selected: entry === active)
      tile.onClick = { [weak self] in self?.select(entry) }
      tile.onPointer = { [weak self, weak tile] event in
        if let self, let tile { self.pointer(event, on: tile, entry: entry) }
      }
      // Built at the right-click, so it says what's true then (Mute while the tab plays sound).
      tile.menuProvider = { [weak self] in self?.menu(for: entry) }
    }
    var counts: [UUID: Int] = [:]
    for entry in pinned + today where !entry.isFolder { if let parent = entry.parentID { counts[parent, default: 0] += 1 } }
    for (row, entry) in zip(pinnedRows + todayRows, pinned + today) {
      row.folderCount = counts[entry.id] ?? 0
      row.animatesFold = foldPending
      row.show(entry, icon: entry.isFolder ? nil : delegate?.sidebarIcon(for: entry), selected: isSelected(entry))
      row.animatesFold = false
      row.onClick = { [weak self] part in self?.clicked(entry, part: part) }
      // A double click on a tab's title renames it; folders open and close on every click.
      row.onDoubleClick = entry.isFolder ? nil : { [weak self] in self?.beginRename(entry) }
      row.onPointer = { [weak self, weak row] event in
        if let self, let row { self.pointer(event, on: row, entry: entry) }
      }
      row.onClose = { [weak self] in
        guard let self else { return }
        self.delegate?.sidebar(self, perform: SidebarRowView.closeAction(for: entry), on: entry)
      }
      row.onSound = { [weak self] in
        guard let self else { return }
        self.delegate?.sidebar(self, perform: .toggleMute, on: entry)
      }
      row.onShare = { [weak self] in
        guard let self else { return }
        self.delegate?.sidebar(self, perform: .stopSharing, on: entry)
      }
      row.menuProvider = { [weak self] in self?.menu(for: entry) }
    }
    needsLayout = true
  }

  func refresh(_ entry: SidebarEntry) {
    let icon = entry.isFolder ? nil : delegate?.sidebarIcon(for: entry)
    if let index = favorites.firstIndex(where: { $0 === entry }) {
      tiles[index].show(entry, icon: icon, selected: entry === active)
    } else if let index = pinned.firstIndex(where: { $0 === entry }) {
      pinnedRows[index].show(entry, icon: icon, selected: isSelected(entry))
    } else if let index = today.firstIndex(where: { $0 === entry }) {
      todayRows[index].show(entry, icon: icon, selected: isSelected(entry))
    }
  }

  func showAddress(_ entry: SidebarEntry?) {
    let level = entry.flatMap { $0.isLive ? $0.tab.flatMap { ConnectionLook.level($0.securityInfo) } : nil }
    addressPill.show(url: entry?.currentURL ?? "", security: level)
  }

  func setNavigation(canGoBack: Bool, canGoForward: Bool, backToolTip: String = "Back") {
    backButton.isEnabled = canGoBack
    if backButton.toolTip != backToolTip {
      backButton.toolTip = backToolTip
      backButton.setAccessibilityLabel(backToolTip)
    }
    forwardButton.isEnabled = canGoForward
  }

  var addressText: String { addressPill.text }
  var addressDebug: [String: Any] { addressPill.debug }

  /// The address field under the top row. Off while the sidebar is docked beside the page's own address bar, which already
  /// shows the address; on while it peeks over that bar or the bar is off.
  var showsAddress = true {
    didSet {
      guard oldValue != showsAddress else { return }
      addressPill.isHidden = !showsAddress
      needsLayout = true
    }
  }
  var addressShown: Bool { showsAddress }
  /// The address field's sliders button: only while the page's own address bar is off, where site controls hang from it.
  /// Peeking over that bar, the panel would hang from the bar's right end, far from the button.
  var showsSiteButton: Bool {
    get { addressPill.showsSiteButton }
    set { addressPill.showsSiteButton = newValue }
  }
  var contentTop: CGFloat {
    showsAddress ? addressPill.frame.maxY + 8 : trafficLightsCenterY + 24
  }
  var siteButton: HoverIconButton { addressPill.siteButton }

  func setNewTabActive(_ active: Bool) {
    newTabRow.setSelected(active)
  }

  override func layout() {
    super.layout()
    let inset = Self.inset
    let width = bounds.width - inset * 2
    let rowCenter = trafficLightsCenterY
    windowLights.isHidden = !reservesTrafficLights
    windowLights.frame = NSRect(x: 14, y: rowCenter - 8, width: WindowLights.width, height: 16)
    toggleButton.frame = NSRect(x: reservesTrafficLights ? 88 : 13, y: rowCenter - 16, width: 32, height: 32)
    let badgeWidth = privateBadge.fittingSize.width
    privateBadge.frame = NSRect(x: showsToggle ? toggleButton.frame.maxX + 4 : toggleButton.frame.minX + 4, y: rowCenter - 11,
                                width: badgeWidth, height: 22)
    reloadButton.frame = NSRect(x: bounds.width - inset - 32 - 2, y: rowCenter - 16, width: 32, height: 32)
    forwardButton.frame = reloadButton.frame.offsetBy(dx: -34, dy: 0)
    backButton.frame = forwardButton.frame.offsetBy(dx: -34, dy: 0)
    // Downloads sit in the sidebar's footer, bottom left.
    downloadsButton.frame = NSRect(x: 13, y: bounds.height - 8 - 32, width: 32, height: 32)
    // The Spaces' icons between the footer's buttons, the + at its right end. A private window has no Spaces.
    newSpaceButton.isHidden = isPrivate
    // Mirrors the Library button (13 pt in), so the Space icons between them sit in the sidebar's middle.
    newSpaceButton.frame = NSRect(x: bounds.width - 13 - 32, y: downloadsButton.frame.minY, width: 32, height: 32)
    spaceDock.isHidden = isPrivate || !spaceDock.shows
    let dockLeft = downloadsButton.frame.maxX + 4
    spaceDock.frame = NSRect(x: dockLeft, y: downloadsButton.frame.minY + 3, width: max(0, newSpaceButton.frame.minX - 4 - dockLeft),
                             height: 26)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    downloadsRing.frame = downloadsButton.bounds
    downloadsRing.path = CGPath(ellipseIn: downloadsButton.bounds.insetBy(dx: 6, dy: 6), transform: nil)
    CATransaction.commit()

    addressPill.frame = NSRect(x: inset, y: rowCenter + 24, width: width, height: 36)
    if libraryClip.superview != nil { layoutLibrary() }
    if let spaceForm {
      spaceForm.frame = NSRect(x: 0, y: contentTop, width: bounds.width, height: max(0, downloadsButton.frame.minY - 6 - contentTop))
    }
    var y = contentTop

    let dragged = isDragging ? drag?.entry : nil
    let target = dragged == nil ? nil : drag?.target
    // Selected tabs dragged with it leave the list while it's lifted (still counted in drop indexes), and the gap holds
    // them all.
    let followers = dragged == nil ? [] : drag?.followerIDs ?? []
    let gapRows = dragged == nil ? 1 : drag?.gapRows ?? 1
    func slots<V: NSView>(_ views: [V], _ entries: [SidebarEntry], gap: Int?) -> [(V, SidebarEntry)?] {
      var list: [(V, SidebarEntry)?] = zip(views, entries).filter { $0.1 !== dragged && !followers.contains(ObjectIdentifier($0.1)) }
      if let gap { list.insert(nil, at: min(gap, list.count)) }
      return list
    }
    var favoriteGap: Int?
    if case .favorites(let index) = target { favoriteGap = index }
    // Rows open a gap where the tab will land, pinned or not; with nothing pinned, the gap opens above a divider. Favorites
    // light up as a whole when a tab comes from elsewhere and take it at the end; with no favorites, aiming above the list
    // opens one lit "Add to Favorites" tile.
    let noFavorites = !favorites.contains { $0 !== dragged && !followers.contains(ObjectIdentifier($0)) }
    let favoriteBand = favoriteGap != nil && noFavorites
    let favoritesLit = favoriteGap != nil && !noFavorites && dragged?.kind != .favorite
    let tileSlots = slots(tiles, favorites, gap: favoritesLit ? nil : favoriteGap)
    let pinnedRest = visibleTree(pinned, without: dragged, hiding: followers)
    let todayRest = visibleTree(today, without: dragged, hiding: followers)
    var pinnedGapSlot: Int?, todayGapSlot: Int?
    var litFolder: UUID?
    switch target {
    case .pinned(let index, _): pinnedGapSlot = pinnedRest.filter { $0.index < index }.count
    case .today(let index, _): todayGapSlot = todayRest.filter { $0.index < index }.count
    case .folder(let id): litFolder = id
    default: break
    }
    // A folder that just opened or closed: its children fade and slide, the rows below slide (only the layers'
    // presentation moves; the views are at their final frames, so hit-testing is right all along).
    let folding = foldPending && dragged == nil
    foldPending = false
    if folding {
      foldSteps = 0
      probeFold()
    }
    var appearing = Set<UUID>()
    func showRows(_ rows: [SidebarRowView], _ entries: [SidebarEntry], _ rest: [TreeRow]) {
      let shown = Set(rest.map { ObjectIdentifier($0.entry) })
      for (row, entry) in zip(rows, entries) {
        if shown.contains(ObjectIdentifier(entry)) || entry === dragged {
          if row.isHidden, folding {
            appearing.insert(entry.id)
            row.alphaValue = 0
          }
          if row.collapsing, !folding {
            row.alphaValue = 1
            row.layer?.removeAnimation(forKey: "fold.opacity")
          }
          row.isHidden = false
          row.collapsing = false
        } else if row.collapsing {
        } else if folding && !row.isHidden {
          row.collapsing = true
        } else {
          row.isHidden = true
          row.alphaValue = 1
        }
        row.dropTarget = entry.id == litFolder
      }
    }
    showRows(pinnedRows, pinned, pinnedRest)
    showRows(todayRows, today, todayRest)
    func treeSlots(_ rows: [SidebarRowView], _ entries: [SidebarEntry], _ rest: [TreeRow], gap: Int?)
      -> [(SidebarRowView, SidebarEntry, Int)?] {
      let rowFor = Dictionary(zip(entries.map(\.id), rows), uniquingKeysWith: { first, _ in first })
      var list: [(SidebarRowView, SidebarEntry, Int)?] = rest.compactMap { item in
        rowFor[item.entry.id].map { ($0, item.entry, item.depth) }
      }
      if let gap { list.insert(nil, at: min(gap, list.count)) }
      return list
    }
    let pinnedSlots = treeSlots(pinnedRows, pinned, pinnedRest, gap: pinnedGapSlot)
    let todaySlots = treeSlots(todayRows, today, todayRest, gap: todayGapSlot)
    foldingNow = folding
    defer { foldingNow = false }

    let columns = tileSlots.isEmpty ? 1 : min(tileSlots.count, 4)
    let rows = tileSlots.isEmpty ? 0 : Int(ceil(Double(tileSlots.count) / Double(columns)))
    let tileWidth = (width - CGFloat(columns - 1) * 8) / CGFloat(columns)
    let tilesHeight = rows == 0 ? 0 : CGFloat(rows) * Self.tileHeight + CGFloat(rows - 1) * 8
    place(tilesView, NSRect(x: inset, y: y, width: width, height: tilesHeight), entry: nil)
    var gapFrame: NSRect?
    for (index, slot) in tileSlots.enumerated() {
      let frame = NSRect(
        x: CGFloat(index % columns) * (tileWidth + 8), y: CGFloat(index / columns) * (Self.tileHeight + 8),
        width: tileWidth, height: Self.tileHeight)
      guard case let (tile, entry)? = slot else {
        gapFrame = frame
        continue
      }
      place(tile, frame, entry: entry)
    }
    show(favoriteHint, at: favoriteBand ? gapFrame : nil)
    show(favoritesGlow, at: favoritesLit ? NSRect(origin: .zero, size: tilesView.frame.size).insetBy(dx: -4, dy: -4) : nil)
    if rows > 0 { y += tilesHeight + 10 }

    let footer: CGFloat = 40
    place(scrollView, NSRect(x: 0, y: y, width: bounds.width, height: max(0, bounds.height - y - inset - footer)), entry: nil)
    var rowY: CGFloat = 0
    // The Space's name heads its list; not in a private window, which has no Spaces.
    spaceHeader.isHidden = isPrivate || shownSpace == nil
    if !spaceHeader.isHidden {
      place(spaceHeader, NSRect(x: inset, y: 0, width: width, height: SpaceHeaderView.height), entry: nil)
      rowY += SpaceHeaderView.height + 2
    }
    if !slideView.isHidden { slideView.frame = pageRegion }
    var placed: [UUID: NSRect] = [:]
    let byID = Dictionary((pinned + today).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    // Where a row that isn't (or wasn't) showing sits: folded into its nearest visible folder.
    func collapsed(_ entry: SidebarEntry, among visible: [UUID: NSRect]) -> NSRect? {
      var parent = entry.parentID, steps = 0
      while let id = parent, steps < 64 {
        if let frame = visible[id], !appearing.contains(id) { return frame }
        parent = byID[id]?.parentID
        steps += 1
      }
      return nil
    }
    var appearingIndex = 0
    var shown = Set<UUID>()
    func placeTree(_ slots: [(SidebarRowView, SidebarEntry, Int)?]) {
      for slot in slots {
        if case let (row, entry, depth)? = slot {
          // Each folder level steps in 16 pt.
          let indent = CGFloat(depth) * Self.folderIndent
          let frame = NSRect(x: inset + indent, y: rowY, width: width - indent, height: Self.rowHeight)
          placed[entry.id] = frame
          if folding {
            // An opening folder's rows appear where they belong, each dropping in a little after the one above, the way an
            // accordion opens, rather than all sliding out from under the folder.
            if appearing.contains(entry.id), collapsed(entry, among: placed) != nil {
              foldPlace(row, frame, from: frame.offsetBy(dx: 0, dy: -Self.foldDrop), alpha: 1,
                        delay: min(0.12, 0.03 * Double(appearingIndex)))
              appearingIndex += 1
            } else {
              foldPlace(row, frame, from: nil, alpha: 1)
            }
          } else if moving, landing[entry.id] == nil, !shownLast.contains(entry.id) {
            foldPlace(row, frame, from: frame.offsetBy(dx: 0, dy: -Self.foldDrop), alpha: 1)
          } else {
            place(row, frame, entry: entry)
          }
          shown.insert(entry.id)
          rowY += Self.rowHeight
        } else {
          rowY += Self.rowHeight * CGFloat(gapRows)
        }
      }
    }
    func fadeCollapsing(_ rows: [SidebarRowView], _ entries: [SidebarEntry]) {
      for (row, entry) in zip(rows, entries) where row.collapsing {
        guard collapsed(entry, among: placed) != nil else {
          row.collapsing = false
          row.isHidden = true
          row.alphaValue = 1
          continue
        }
        // A closing folder's rows fade where they are, drifting up a touch, while the rows below slide up over them.
        if folding {
          row.layer?.zPosition = -1
          foldPlace(row, row.frame.offsetBy(dx: 0, dy: -Self.foldDrop / 2), from: nil, alpha: 0, quick: true)
        }
        // Another layout during the fade leaves it where it is fading.
      }
    }
    placeTree(pinnedSlots)
    separator.isHidden = pinnedSlots.isEmpty
    if !separator.isHidden {
      let lineY = rowY + 12
      place(separator, NSRect(x: 22, y: lineY, width: max(0, bounds.width - 44), height: 1), entry: nil)
      rowY = lineY + 30 - Self.rowHeight / 2
    }
    place(newTabRow, NSRect(x: inset, y: rowY, width: width, height: Self.rowHeight), entry: nil)
    rowY += Self.rowHeight
    placeTree(todaySlots)
    fadeCollapsing(pinnedRows, pinned)
    fadeCollapsing(todayRows, today)
    shownLast = shown
    moving = false
    content.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(rowY + inset, scrollView.frame.height))
    landing = [:]
    revealActiveIfNeeded()
    // A layout during a slide put the incoming rows home: they land there, and the slide goes on from it.
    if !incomingRows.isEmpty || incomingTiles != nil {
      incomingRows = incomingRows.map { ($0.view, $0.view.frame.origin, $0.index, $0.header) }
      if incomingTiles != nil { incomingTiles = tilesView.frame.origin }
      moveIncoming(progress: slideSpring.value)
    }
  }

  // MARK: Active tab in view

  /// Set when the active tab changes (`show`): the next layout scrolls its row into view if it's out of it (⌃Tab, ⌘1–9,
  /// Switch to Tab, a new tab at the top of Today, a close).
  var revealsActive = false
  static var activeReveals = 0

  private func revealActiveIfNeeded() {
    guard revealsActive else { return }
    revealsActive = false
    guard !isDragging, let active,
          let row = zip(pinnedRows + todayRows, pinned + today).first(where: { $0.1 === active })?.0, !row.isHidden
    else { return }
    let clip = scrollView.contentView
    let visible = clip.bounds
    let frame = row.frame
    guard frame.minY < visible.minY || frame.maxY > visible.maxY else { return }
    // Half a row of room past it, so the tab doesn't sit against the edge.
    let wanted = frame.minY < visible.minY ? frame.minY - Self.rowHeight / 2 : frame.maxY + Self.rowHeight / 2 - visible.height
    let next = NSPoint(x: 0, y: min(max(wanted, 0), max(0, content.frame.height - visible.height)).rounded())
    Self.activeReveals += 1
    if window == nil || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      clip.scroll(to: next)
      scrollView.reflectScrolledClipView(clip)
      return
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.22
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      clip.animator().setBoundsOrigin(next)
    } completionHandler: { [weak self] in
      guard let self else { return }
      self.scrollView.reflectScrolledClipView(clip)
    }
  }

  var debugActiveInView: [String: Any] {
    layoutSubtreeIfNeeded()
    let visible = scrollView.contentView.bounds
    let row = active.flatMap { a in zip(pinnedRows + todayRows, pinned + today).first(where: { $0.1 === a })?.0 }
    let inView = row.map { !$0.isHidden && $0.frame.minY >= visible.minY - 0.5 && $0.frame.maxY <= visible.maxY + 0.5 }
    return ["scrollY": Double(visible.minY), "activeInView": inView ?? NSNull(), "reveals": Self.activeReveals]
  }

  func debugScroll(to y: CGFloat) {
    layoutSubtreeIfNeeded()
    let clip = scrollView.contentView
    clip.scroll(to: NSPoint(x: 0, y: min(max(y, 0), max(0, content.frame.height - clip.bounds.height))))
    scrollView.reflectScrolledClipView(clip)
  }

  /// A double click on the sidebar's empty space (below and between its rows, not its top bar) opens a new tab.
  override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    if event.clickCount == 2, point.y >= scrollView.frame.minY, point.y <= scrollView.frame.maxY, delegate != nil {
      emptyDoubleClicks += 1
      delegate?.sidebarNewTab(self)
      return
    }
    super.mouseDown(with: event)
  }

  private(set) var emptyDoubleClicks = 0

  func debugDoubleClickEmpty() -> Bool {
    guard let window else { return false }
    layoutSubtreeIfNeeded()
    let point = convert(NSPoint(x: bounds.midX, y: scrollView.frame.maxY - 4), to: nil)
    guard let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [],
                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                         context: nil, eventNumber: 0, clickCount: 2, pressure: 1) else { return false }
    mouseDown(with: event)
    return true
  }

  typealias TreeRow = (index: Int, entry: SidebarEntry, depth: Int)

  /// A section's rows that show (pinned, or Today with its folders), in order, with their depth and their index in the
  /// section without `dragged` (and, for a dragged folder, without what's inside it). A closed folder hides what's inside,
  /// except the active tab, which stays in sight; `hiding` (the selected tabs dragged with it) don't show but still count.
  func visibleTree(_ list: [SidebarEntry], without dragged: SidebarEntry?, hiding: Set<ObjectIdentifier> = []) -> [TreeRow] {
    let byID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    func ancestors(_ entry: SidebarEntry) -> [SidebarEntry] {
      var list: [SidebarEntry] = []
      var parent = entry.parentID
      while let id = parent, let folder = byID[id], list.count < 64 {
        list.append(folder)
        parent = folder.parentID
      }
      return list
    }
    var result: [TreeRow] = []
    var index = 0
    for entry in list {
      let chain = ancestors(entry)
      if let dragged, entry === dragged || chain.contains(where: { $0 === dragged }) { continue }
      defer { index += 1 }
      if hiding.contains(ObjectIdentifier(entry)) { continue }
      if entry !== active, chain.contains(where: { !($0.isOpen ?? true) }) { continue }
      result.append((index, entry, chain.count))
    }
    return result
  }


  // MARK: Folder motion state

  var moving = false
  /// The rows the last layout showed, to tell which ones a change brings in.
  var shownLast: Set<UUID> = []

  // MARK: Folder fold state

  var foldingNow = false

  // MARK: Drag and drop state
  /// A closed folder a tab is held over springs open after a moment, so it can be dropped between the folder's tabs.
  var springOpen: DispatchWorkItem?

  // MARK: Drops from elsewhere state
  let dropPlaceholder = SidebarEntry(kind: .today, url: "")
  /// A drag from elsewhere came over the sidebar (true) or left it, dropped or ended (false): a peeking sidebar stays out
  /// while one is over it.
  var onExternalDrag: ((Bool) -> Void)?

  // MARK: Selection state
  /// Tabs picked with ⌘-click or ⇧-click, in sidebar order: empty unless two or more are.
  var selection: [SidebarEntry] = []
  var selectionAnchor: SidebarEntry?
  /// A selected tab pressed without a modifier: released without a drag, the selection ends.
  var pendingClear: SidebarEntry?

  // MARK: Row menus state
  /// The Library sheet (`LibrarySheetView`), slid up out of the footer over the list; nil when closed. Setting it slides
  /// the new one up on the sidebar's spring; nil slides the shown one back down behind the footer.
  var librarySheet: LibrarySheetView? {
    didSet {
      guard oldValue !== librarySheet else { return }
      if libraryClip.superview == nil { addSubview(libraryClip, positioned: .above, relativeTo: scrollView) }
      libraryClip.isHidden = false
      libraryClip.frame = libraryFrame
      if let librarySheet {
        // Rows and tiles lit under the pointer stay lit under the sheet otherwise.
        (pinnedRows + todayRows).forEach { $0.setHovered(false) }
        tiles.forEach { $0.setHovered(false) }
        leavingSheet?.removeFromSuperview()
        leavingSheet = nil
        libraryClip.addSubview(librarySheet)
        librarySheet.frame = NSRect(x: 0, y: libraryClip.bounds.height, width: libraryClip.bounds.width,
                                    height: libraryClip.bounds.height + LibrarySheetView.radius)
        librarySpring.jump(to: 0)
        slideLibrary(to: 1)
      } else {
        leavingSheet = oldValue
        slideLibrary(to: 0)
      }
    }
  }
  let libraryClip = LibraryClipView()
  var leavingSheet: LibrarySheetView?
  lazy var librarySpring = Spring(value: 0, response: Spring.response, dampingRatio: 0.9) { [weak self] _ in
    self?.layoutLibrary()
  }
  var spaceForm: NSView? {
    didSet {
      oldValue?.removeFromSuperview()
      if let spaceForm { addSubview(spaceForm) }
      needsLayout = true
    }
  }

  // MARK: Spaces state
  var shownSpace: SidebarSpace?
  /// Where each Space's list was scrolled when you left it (this run only).
  var spaceScroll: [UUID: CGFloat] = [:]
  var spaces: [SidebarSpace] = []
  var spaceIndex = 0
  var previousSpaceIndex: Int?
  /// A swipe ended on another Space and already shows it: the switch that follows doesn't slide again.
  var swipeLanded = false
  lazy var slideSpring = Spring(value: 0, response: SpaceSlide.response, dampingRatio: SpaceSlide.damping) {
    [weak self] value in self?.slideMoved(value)
  }
  var slideTarget: (from: Int, to: Int)?
  var slideDone: ((Bool) -> Void)?
  var slideCount = 0
  var swipeCommits = 0
  var swipeCancels = 0
  var lastBlankBands = 0
  var slideRunning = false
  /// The incoming list's rows while a slide runs: each with where it lands, its place below the name, and the name.
  var incomingRows: [(view: NSView, home: NSPoint, index: Int, header: Bool)] = []

  var incomingTiles: NSPoint?
  var settledEarly = 0
  // Two fingers across the sidebar change Space: the list follows them 1:1, then springs onto a Space with the speed they
  // let go at. A gesture stays the list's until it has moved 6 pt and clearly sideways (1.3 times its vertical travel,
  // after Circa's probation); until then its events scroll the list as usual. Past the first or last Space the list
  // stretches and comes back (rubber band). It lands past half way, or on a flick (500 pt/s over the last 0.1 s, 12 pt
  // moved); a flick back cancels.
  struct Swipe {
    let from: Int
    var to: Int?
    var travel: CGFloat = 0
    var samples: [(time: TimeInterval, travel: CGFloat)] = []
    var old: SpaceSlide.Shot?
    let saved: (favorites: [SidebarEntry], pinned: [SidebarEntry], today: [SidebarEntry], active: SidebarEntry?)
    var edge = false
  }
  var swipe: Swipe?
  var probe: (dx: CGFloat, dy: CGFloat, fingers: CGFloat)?
  /// The gesture has momentum events coming that belong to a swipe (they're swallowed, never a second swipe).
  var swipeOwnsMomentum = false
  static let swipeProbe: CGFloat = 6
  static let swipeFlick: CGFloat = 500
  static let swipeReverse: CGFloat = 250
  var debugSwipeTime: TimeInterval?
}
