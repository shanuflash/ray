import AppKit

enum SidebarRowAction {
  case pin, unpin, addToFavorites, removeFromFavorites, backToPinned, close, unload
  case toggleFolder, newFolder, newNestedFolder, renameFolder, removeFromFolder, deleteFolder
  case changeIcon, pinFolder, unpinFolder, newTabInFolder, closeFolderTabs
  case moveToFolder(UUID)
  case setColor(String?), setIcon(String?)
  /// A tab's link to the clipboard; a folder's, every tab's in it; several selected tabs', all of theirs.
  case copyLinks
  /// Share Folder…: the macOS share picker with the folder's links, at its row.
  case shareFolder
  /// A copy right after it: a tab with its history (the engine's duplicate), a folder with everything inside it.
  case duplicate
  /// Mute or Unmute: the tab's sound.
  case toggleMute
  /// The share mark's click: stops the share the tab is in (shared or sharing).
  case stopSharing
  /// Move to › Pinned (the end of the pinned tabs) and Move to › Today (its top), from anywhere.
  case moveToPinned, moveToToday
  /// Edit Pinned Page › Replace Pinned URL with Current, and Edit…'s inline field (`setPinnedURL` commits it).
  case replacePinnedURL, editPinnedURL
  case setPinnedURL(String)
  /// Move to › a Space: to the top of that Space's Today (tabs) or the end of its pinned (pinned tabs, folders).
  case moveToSpace(UUID)
}

/// Where a dragged entry lands. Indexes count the section without the dragged entry (for a folder, without
/// everything inside it too); `pinned` and `today` also say which folder it lands in, `folder` drops into one (in
/// either section) at its end.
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
  /// ⌥-drag: a copy of the tab goes there and the tab stays (Arc's).
  func sidebar(_ sidebar: SidebarView, duplicate entry: SidebarEntry, to target: SidebarDropTarget)
  /// Links, files or text dropped from a page, Finder or another app: tabs where they landed (Arc's).
  func sidebar(_ sidebar: SidebarView, drop items: [SidebarDroppedItem], to target: SidebarDropTarget) -> Bool
  func sidebar(_ sidebar: SidebarView, rename entry: SidebarEntry, to title: String)
  /// A tab's own name, as typed in its row (empty: back to the page's title).
  func sidebar(_ sidebar: SidebarView, name entry: SidebarEntry, as name: String)
  func sidebarNewTab(_ sidebar: SidebarView)
  func sidebarSelectionChanged(_ sidebar: SidebarView)
  func sidebarOpenAddress(_ sidebar: SidebarView)
  func sidebarToggle(_ sidebar: SidebarView)
  func sidebarBack(_ sidebar: SidebarView)
  /// ⌘-click or a middle click on Back or Forward: that page in a new tab.
  func sidebarHistoryInNewTab(_ sidebar: SidebarView, forward: Bool)
  func sidebarHistory(_ sidebar: SidebarView, forward: Bool, from button: HistoryButton)
  func sidebarForward(_ sidebar: SidebarView)
  func sidebarReload(_ sidebar: SidebarView)
  func sidebarIcon(for entry: SidebarEntry) -> NSImage?
  func sidebarSiteControls(_ sidebar: SidebarView)
  func sidebarDownloads(_ sidebar: SidebarView, anchor: NSView)
  func sidebarBookmarks(_ sidebar: SidebarView, anchor: NSView)
  /// Spaces (`// MARK: Spaces`): the footer's icons, its +, the Space's menu, and what a swipe shows on its way.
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
  /// A private window's sidebar: near-black with a purple cast.
  static let privateBackground = NSColor(srgbRed: 0.105, green: 0.078, blue: 0.157, alpha: 1)
}

/// What a drop from elsewhere carries, as read from the pasteboard; the window controller checks each through
/// `AddressInput` before anything opens.
enum SidebarDroppedItem: Equatable {
  case link(String)
  case file(URL)
  case text(String)
}

private final class SidebarDrag {
  let entry: SidebarEntry
  let view: NSView
  let press: NSPoint
  var ghost: NSView?
  var pointer: NSPoint
  var grab = NSPoint.zero
  var lifted = false
  var target: SidebarDropTarget?
  /// Its first place (where it was lifted from) has been found.
  var placed = false

  init(entry: SidebarEntry, view: NSView, press: NSPoint) {
    self.entry = entry
    self.view = view
    self.press = press
    pointer = press
  }
}

/// Neighbours make room and the dropped item settles on a critically damped spring (ω 90 rad/s, about 70 ms),
/// as Ardia measured Dia's sidebar.
private enum Slide {
  /// A folder opening or closing: a softer spring with a little give (ω ≈ 20 rad/s, ζ ≈ 0.9, about 0.35 s), so the
  /// rows below are seen gliding to their places, as Arc's folders do.
  static let foldStiffness: CGFloat = 400, foldDamping: CGFloat = 36

  static func isMoving(_ view: NSView) -> Bool { view.layer?.animation(forKey: "slide.position") != nil }

  static func move(_ view: NSView, to frame: NSRect, soft: Bool = false) {
    guard view.frame != frame else { return }
    guard let layer = view.layer else {
      view.frame = frame
      return
    }
    let source = layer.animation(forKey: "slide.position") != nil ? (layer.presentation() ?? layer) : layer
    let fromPosition = source.position, fromBounds = source.bounds
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    view.frame = frame
    CATransaction.commit()
    add("position", from: NSValue(point: fromPosition), to: NSValue(point: layer.position), on: layer, soft: soft)
    add("bounds", from: NSValue(rect: fromBounds), to: NSValue(rect: layer.bounds), on: layer, soft: soft)
  }

  static func stop(_ view: NSView) {
    view.layer?.removeAnimation(forKey: "slide.position")
    view.layer?.removeAnimation(forKey: "slide.bounds")
  }

  private static func add(_ key: String, from: NSValue, to: NSValue, on layer: CALayer, soft: Bool) {
    guard from != to else {
      layer.removeAnimation(forKey: "slide." + key)
      return
    }
    let animation = CASpringAnimation(keyPath: key)
    animation.mass = 1
    animation.stiffness = soft ? foldStiffness : 8100
    animation.damping = soft ? foldDamping : 180
    animation.fromValue = from
    animation.toValue = to
    animation.duration = animation.settlingDuration
    layer.add(animation, forKey: "slide." + key)
  }
}

private protocol Liftable: NSView {
  func setLifted(_ lifted: Bool)
}

final class SidebarView: NSView {
  static let width: CGFloat = 267
  static let rowHeight: CGFloat = 41
  /// How far an opening folder's rows drop into place.
  static let foldDrop: CGFloat = 10
  private static let inset: CGFloat = 8
  private static let tileHeight: CGFloat = 46

  weak var delegate: SidebarViewDelegate?
  var trafficLightsCenterY: CGFloat = 20 { didSet { if oldValue != trafficLightsCenterY { needsLayout = true } } }
  var reservesTrafficLights = true { didSet { if oldValue != reservesTrafficLights { needsLayout = true } } }

  private let windowLights = WindowLights()
  private let toggleButton = HoverIconButton.make("sidebar.left", label: "Hide Sidebar", size: 15)
  private let backButton = HoverIconButton.make("arrow.left", label: "Back", size: 15, history: true)
  private let forwardButton = HoverIconButton.make("arrow.right", label: "Forward", size: 15, history: true)
  private let reloadButton = HoverIconButton.make("arrow.clockwise", label: "Reload", size: 15)
  /// Arc's Library spot (owner's pick A, 2026-11-27): one button for Downloads and Bookmarks, so the Space icons sit
  /// centred between it and the +.
  private let downloadsButton = HoverIconButton.make("archivebox", label: "Library", size: 15)
  private let privateBadge = PrivateBadge()
  /// Settings › Show the sidebar button: off, the top row has none (⌘S still toggles the sidebar).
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
  private let downloadsRing = CAShapeLayer()
  private let addressPill = AddressPill()
  private let tilesView = FlippedView()
  private let scrollView = SpaceSwipeScrollView()
  private let content = FlippedView()
  private let separator = NSView()
  private let newTabRow = SidebarRowView()
  private let favoriteHint = DropHintView(symbol: "star", title: "Add to Favorites", inset: 0)
  private let favoritesGlow = DropHintView(symbol: nil, title: "", inset: 0)
  private let spaceHeader = SpaceHeaderView()
  private let spaceDock = SpaceDockView()
  private let newSpaceButton = HoverIconButton.make("plus", label: "New Space", size: 15)
  private let slideView = SpaceSlide()

  private var tiles: [FavoriteTileView] = []
  private var pinnedRows: [SidebarRowView] = []
  private var todayRows: [SidebarRowView] = []
  private(set) var favorites: [SidebarEntry] = []
  private(set) var pinned: [SidebarEntry] = []
  private(set) var today: [SidebarEntry] = []
  private var active: SidebarEntry?
  private var drag: SidebarDrag?
  private var pendingShow: (() -> Void)?
  private var landing: [UUID: NSRect] = [:]
  /// Each folder's last open state, to tell a toggle (animated) from any other refresh.
  private var folderOpen: [UUID: Bool] = [:]
  /// Set by `show` when a folder opened or closed; the next layout slides rows and fades its children.
  private var foldPending = false
  /// Frames in which a fold was drawn part-way, and whether one is still running (test builds only; see `probeFold`).
  private(set) var foldSteps = 0
  private var foldLink: CADisplayLink?
  private var autoscroll: CADisplayLink?
  private static let liftDistance: CGFloat = 4
  private static let folderIndent: CGFloat = 16
  private var pendingRename: UUID?
  /// A favorite being renamed: a lifted row under its tile holds the field (tiles have no title of their own).
  private var tileEditor: (row: SidebarRowView, entry: SidebarEntry)?
  private static let scrollEdge: CGFloat = 28

  var isDragging: Bool { drag?.lifted == true }
  /// Ticks played while dragging tabs, for the state log.
  static var hapticTicks = 0

  /// Settings › Fade icons of unloaded tabs: how a tab's icon is drawn while its page isn't loaded (Ardia's sleeping
  /// opacity), and whole otherwise or with the setting off (Arc's look).
  static func iconAlpha(for entry: SidebarEntry) -> CGFloat {
    !entry.isFolder && !entry.isLive && RaySettings.shared[.fadeUnloadedTabs] ? 0.45 : 1
  }

  enum Sound: String { case playing, muted }

  /// A tab's sound mark: while it plays (the engine counts it audible until 2 s after the sound stops, so a pause
  /// between songs doesn't flicker) and for as long as it's muted. None for unloaded or silent tabs.
  static func sound(for entry: SidebarEntry) -> Sound? {
    guard !entry.isFolder, entry.isLive, let tab = entry.tab, !tab.closed else { return nil }
    return tab.muted ? .muted : tab.audible ? .playing : nil
  }

  /// A tab's share mark (`ScreenShares`): the tab being shared, or the tab sharing.
  static func share(for entry: SidebarEntry) -> ShareMark? {
    guard !entry.isFolder, entry.isLive, let tab = entry.tab, !tab.closed else { return nil }
    return ScreenShares.shared.mark(for: tab)
  }

  override init(frame: NSRect) {
    super.init(frame: frame)
    // Nothing of the sidebar's draws past its edges: a Space switch moves the favorites and rows a whole width
    // sideways, and they showed over the page (the owner's recording, 2026-12-01).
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
    // A switch while the last one is still sliding (⌃1 ⌃2 quickly): that one lands first, so the list pictured
    // leaving is whole and in place, and this one slides too (it used to cut over with no slide).
    if switching, !swipeLanded { settleSlideNow() }
    // Another Space's lists: picture the one leaving before its rows change, unless a swipe already showed this one.
    let leaving = switching && !swipeLanded && window != nil ? currentShot() : nil
    swipeLanded = false
    if let space {
      shownSpace = space
      spaceHeader.show(space)
    }
    self.spaces = spaces
    self.spaceIndex = spaceIndex
    spaceDock.show(spaces, current: spaceIndex)
    showLists(favorites: favorites, pinned: pinned, today: today, active: active)
    if switching {
      scrollView.contentView.scroll(to: .zero)
      scrollView.reflectScrolledClipView(scrollView.contentView)
    }
    if let leaving { slide(from: leaving, forward: spaceIndex > (previousSpaceIndex ?? spaceIndex)) }
    previousSpaceIndex = spaceIndex
  }

  private func showLists(favorites: [SidebarEntry], pinned: [SidebarEntry], today: [SidebarEntry], active: SidebarEntry?) {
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
      // A double click on a tab's title renames it (Arc's row tip says so); folders open and close on every click.
      row.onDoubleClick = entry.isFolder ? nil : { [weak self] in self?.beginRename(entry) }
      row.onPointer = { [weak self, weak row] event in
        if let self, let row { self.pointer(event, on: row, entry: entry) }
      }
      row.onClose = { [weak self] in
        guard let self else { return }
        self.delegate?.sidebar(self, perform: entry.kind == .today ? .close : .unload, on: entry)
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
  /// For tests: the connection look, whether its icon shows, and how far the text's middle is from the field's.
  var addressDebug: [String: Any] { addressPill.debug }

  /// The address field under the top row. Off while the sidebar is docked beside the page's own address bar, which
  /// already shows the address (as in Dia); on while it peeks over that bar or the bar is off.
  var showsAddress = true {
    didSet {
      guard oldValue != showsAddress else { return }
      addressPill.isHidden = !showsAddress
      needsLayout = true
    }
  }
  var addressShown: Bool { showsAddress }
  /// The address field's sliders button: only while the page's own address bar is off, where site controls hang from
  /// it. Peeking over that bar, the panel would hang from the bar's right end, far from the button.
  var showsSiteButton: Bool {
    get { addressPill.showsSiteButton }
    set { addressPill.showsSiteButton = newValue }
  }
  /// Where the sidebar's content starts: below the address field, or where it would be.
  private var contentTop: CGFloat {
    showsAddress ? addressPill.frame.maxY + 8 : trafficLightsCenterY + 24
  }
  /// The address field's sliders button (site controls), as the page address bar has.
  var siteButton: HoverIconButton { addressPill.siteButton }

  var debugToggleCenter: String {
    let frame = toggleButton.convert(toggleButton.bounds, to: nil)
    return String(format: "%.1f,%.1f", frame.midX, (window?.contentView?.bounds.height ?? 0) - frame.midY)
  }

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
    // Downloads sit in the sidebar's footer, bottom left, where Arc keeps its footer buttons.
    downloadsButton.frame = NSRect(x: 13, y: bounds.height - 8 - 32, width: 32, height: 32)
    // The Spaces' icons between the footer's buttons, Arc's + at its right end. A private window has no Spaces.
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
    func slots<V: NSView>(_ views: [V], _ entries: [SidebarEntry], gap: Int?) -> [(V, SidebarEntry)?] {
      var list: [(V, SidebarEntry)?] = zip(views, entries).filter { $0.1 !== dragged }
      if let gap { list.insert(nil, at: min(gap, list.count)) }
      return list
    }
    var favoriteGap: Int?
    if case .favorites(let index) = target { favoriteGap = index }
    // Rows open a gap where the tab will land, pinned or not; with nothing pinned, the gap opens above a divider.
    // Favorites, as in Arc, light up as a whole when a tab comes from elsewhere and take it at the end; with no
    // favorites, aiming above the list opens one lit "Add to Favorites" tile.
    let noFavorites = !favorites.contains { $0 !== dragged }
    let favoriteBand = favoriteGap != nil && noFavorites
    let favoritesLit = favoriteGap != nil && !noFavorites && dragged?.kind != .favorite
    let tileSlots = slots(tiles, favorites, gap: favoritesLit ? nil : favoriteGap)
    let pinnedRest = visibleTree(pinned, without: dragged)
    let todayRest = visibleTree(today, without: dragged)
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
          // Still fading out from an earlier toggle: its completion hides it.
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
    // The Space's name heads its list (Arc's); not in a private window, which has no Spaces.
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
          // Each folder level steps in 16 pt, as Arc's and Ardia's folders do.
          let indent = CGFloat(depth) * Self.folderIndent
          let frame = NSRect(x: inset + indent, y: rowY, width: width - indent, height: Self.rowHeight)
          placed[entry.id] = frame
          if folding {
            // An opening folder's rows appear where they belong, each dropping in a little after the one above, the
            // way an accordion opens, rather than all sliding out from under the folder.
            if appearing.contains(entry.id), collapsed(entry, among: placed) != nil {
              foldPlace(row, frame, from: frame.offsetBy(dx: 0, dy: -Self.foldDrop), alpha: 1,
                        delay: min(0.12, 0.03 * Double(appearingIndex)))
              appearingIndex += 1
            } else {
              foldPlace(row, frame, from: nil, alpha: 1)
            }
          } else if moving, landing[entry.id] == nil, !shownLast.contains(entry.id) {
            // New in this change (a folder just made, a tab that came in): it drops in where it lands.
            foldPlace(row, frame, from: frame.offsetBy(dx: 0, dy: -Self.foldDrop), alpha: 1)
          } else {
            place(row, frame, entry: entry)
          }
          shown.insert(entry.id)
        }
        rowY += Self.rowHeight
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

  /// Set when the active tab changes (`show`): the next layout scrolls its row into view if it's out of it, as Arc's
  /// list follows the tab you go to (⌃Tab, ⌘1–9, Switch to Tab, a new tab at the top of Today, a close).
  private var revealsActive = false
  /// For the state log: how many times the list scrolled to show the active tab.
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

  /// For tests: how far the list is scrolled, and whether the active tab's row is in view.
  var debugActiveInView: [String: Any] {
    layoutSubtreeIfNeeded()
    let visible = scrollView.contentView.bounds
    let row = active.flatMap { a in zip(pinnedRows + todayRows, pinned + today).first(where: { $0.1 === a })?.0 }
    let inView = row.map { !$0.isHidden && $0.frame.minY >= visible.minY - 0.5 && $0.frame.maxY <= visible.maxY + 0.5 }
    return ["scrollY": Double(visible.minY), "activeInView": inView ?? NSNull(), "reveals": Self.activeReveals]
  }

  /// For tests: scrolls the list to `y` at once (a user's scroll).
  func debugScroll(to y: CGFloat) {
    layoutSubtreeIfNeeded()
    let clip = scrollView.contentView
    clip.scroll(to: NSPoint(x: 0, y: min(max(y, 0), max(0, content.frame.height - clip.bounds.height))))
    scrollView.reflectScrolledClipView(clip)
  }

  /// A double click on the sidebar's empty space (below and between its rows, not its top bar) opens a new tab, as
  /// Arc's does.
  override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    if event.clickCount == 2, point.y >= scrollView.frame.minY, point.y <= scrollView.frame.maxY, delegate != nil {
      emptyDoubleClicks += 1
      delegate?.sidebarNewTab(self)
      return
    }
    super.mouseDown(with: event)
  }

  /// For tests and the state log: double clicks on empty space so far.
  private(set) var emptyDoubleClicks = 0

  /// For tests: a double click below the last row.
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
  /// section without `dragged` (and, for a dragged folder, without what's inside it). A closed folder hides what's
  /// inside, except the active tab, which stays in sight as Ardia and Crest keep it.
  private func visibleTree(_ list: [SidebarEntry], without dragged: SidebarEntry?) -> [TreeRow] {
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
      if entry !== active, chain.contains(where: { !($0.isOpen ?? true) }) { continue }
      result.append((index, entry, chain.count))
    }
    return result
  }

  // MARK: Folder motion

  /// Set by `animateNextChange`: the next layout slides rows from where they are now and drops new ones in.
  private var moving = false
  /// The rows the last layout showed, to tell which ones a change brings in.
  private var shownLast: Set<UUID> = []

  /// Before a change that moves rows around (a folder made, a tab put in or out of one, a folder pinned): the next
  /// layout slides every row from where it's drawn now to its new place, as a drop does, and new rows drop in.
  func animateNextChange() {
    guard window != nil, !isDragging, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    for (view, entry) in shownViews where !view.isHidden {
      guard let parent = view.superview else { continue }
      let frame = view.layer?.animation(forKey: "slide.position") != nil ? view.layer?.presentation()?.frame : nil
      landing[entry.id] = convert(frame ?? view.frame, from: parent)
    }
    moving = true
    Self.changesAnimated += 1
  }

  /// Changes animated so far, for the state log (checks record motion app-side).
  static var changesAnimated = 0

  /// A row's icon (a folder's, a tab's, a favorite tile's), in `view`'s coordinates (where Change Icon's panel and
  /// Share Folder's picker point), nil when it isn't showing.
  func iconFrame(of entry: SidebarEntry, in view: NSView) -> NSRect? {
    layoutSubtreeIfNeeded()
    if let index = favorites.firstIndex(where: { $0 === entry }), index < tiles.count {
      let tile = tiles[index]
      return tile.isHidden ? nil : tile.iconView.convert(tile.iconView.bounds, to: view)
    }
    guard let row = zip(pinnedRows + todayRows, pinned + today).first(where: { $0.1 === entry })?.0, !row.isHidden else { return nil }
    row.scrollToVisible(row.bounds)
    return row.iconView.convert(row.iconView.bounds, to: view)
  }

  /// Starts renaming a folder or a tab in place (a new folder starts this way; rows' menus have Rename…, and a tab's
  /// title takes a double click). A favorite's name is edited in a lifted row under its tile.
  func beginRename(_ entry: SidebarEntry) {
    beginEditing(entry, text: nil) { [weak self] name in
      guard let self else { return }
      if entry.isFolder {
        self.delegate?.sidebar(self, rename: entry, to: name)
      } else {
        self.delegate?.sidebar(self, name: entry, as: name)
      }
    }
  }

  /// Edit Pinned Page › Edit…: the pinned address in the same inline field rename uses (Arc's pinned page editor).
  func beginEditPinnedURL(_ entry: SidebarEntry) {
    guard let pinnedURL = entry.pinnedURL else { return }
    beginEditing(entry, text: pinnedURL) { [weak self] text in
      guard let self else { return }
      self.delegate?.sidebar(self, perform: .setPinnedURL(text), on: entry)
    }
  }

  /// The row's (or a favorite's lifted row's) field, starting on `text` (nil: the title), committing what's typed.
  private func beginEditing(_ entry: SidebarEntry, text: String?, _ done: @escaping (String) -> Void) {
    pendingRename = entry.id
    DispatchQueue.main.async { [weak self] in
      guard let self, self.pendingRename == entry.id else { return }
      self.pendingRename = nil
      self.layoutSubtreeIfNeeded()
      let commit: (String?) -> Void = { name in
        if let name { done(name) }
      }
      if let index = self.favorites.firstIndex(where: { $0 === entry }), index < self.tiles.count {
        self.beginTileRename(entry, under: self.tiles[index], text: text, commit)
        return
      }
      guard let row = zip(self.pinnedRows + self.todayRows, self.pinned + self.today).first(where: { $0.1 === entry })?.0,
            !row.isHidden else { return }
      row.scrollToVisible(row.bounds)
      row.beginRename(text: text, commit)
    }
  }

  private func beginTileRename(_ entry: SidebarEntry, under tile: FavoriteTileView, text: String?,
                               _ commit: @escaping (String?) -> Void) {
    tileEditor?.row.removeFromSuperview()
    let row = SidebarRowView()
    row.show(entry, icon: delegate?.sidebarIcon(for: entry), selected: false)
    let below = tile.convert(tile.bounds, to: self)
    row.frame = NSRect(x: Self.inset, y: below.maxY + 4, width: bounds.width - Self.inset * 2, height: Self.rowHeight)
    row.setLifted(true)
    addSubview(row)
    tileEditor = (row, entry)
    row.beginRename(text: text) { [weak self, weak row] name in
      if let self, let row, self.tileEditor?.row === row { self.tileEditor = nil }
      row?.removeFromSuperview()
      commit(name)
    }
  }

  /// Closes an entry's open rename field, keeping the old name (for tests that commit a name themselves).
  func cancelRename(_ entry: SidebarEntry) {
    renameRows.first { $0.1 === entry && $0.0.isRenaming }?.0.cancelRename()
  }

  /// The rows that can hold a rename field, with what each shows.
  private var renameRows: [(SidebarRowView, SidebarEntry)] {
    Array(zip(pinnedRows + todayRows, pinned + today)) + (tileEditor.map { [($0.row, $0.entry)] } ?? [])
  }

  /// Shows a drop hint at a frame (appearing in place, then following the layout), or hides it.
  private func show(_ hint: NSView, at frame: NSRect?) {
    if let frame, hint.isHidden { hint.frame = frame }
    hint.isHidden = frame == nil
    if let frame { place(hint, frame, entry: nil) }
  }

  // MARK: Folder fold

  /// True while the layout that began a fold is placing views.
  private var foldingNow = false

  /// Sets a frame and a fade for one pinned row of a folding layout: from where it is drawn now (or `start`, for a
  /// row that appears from inside its folder), sliding on the soft spring, fading towards `alpha`. A row that fades
  /// out is hidden when it's done, unless it was toggled back by then.
  private func foldPlace(_ row: SidebarRowView, _ frame: NSRect, from start: NSRect?, alpha: CGFloat,
                         delay: CFTimeInterval = 0, quick: Bool = false) {
    row.foldToken &+= 1
    let token = row.foldToken
    if alpha > 0 { row.layer?.zPosition = 0 }
    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak row] in
      guard let row, row.foldToken == token, row.collapsing else { return }
      row.collapsing = false
      row.isHidden = true
      row.alphaValue = 1
      row.layer?.zPosition = 0
    }
    if let start {
      Slide.stop(row)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      row.frame = NSRect(x: frame.minX, y: start.minY, width: frame.width, height: frame.height)
      CATransaction.commit()
    }
    Slide.move(row, to: frame, soft: true)
    row.fade(to: alpha, from: start == nil ? nil : 0, delay: delay, duration: quick ? 0.1 : 0.22)
    CATransaction.commit()
  }

  /// Test builds only: counts the frames in which a pinned row is drawn part-way through a fold (the layers'
  /// animations run on the render server, so nothing else in the app sees them), and says when the last one ends.
  private func probeFold() {
    #if RAY_TEST_HOOKS
    guard foldLink == nil else { return }
    let link = displayLink(target: self, selector: #selector(sampleFold(_:)))
    link.add(to: .main, forMode: .common)
    foldLink = link
    #endif
  }

  @objc private func sampleFold(_ link: CADisplayLink) {
    var running = false, between = false
    for row in pinnedRows + todayRows {
      guard let layer = row.layer else { continue }
      if Slide.isMoving(row) || layer.animation(forKey: "fold.opacity") != nil { running = true }
      if let shown = layer.presentation(),
         abs(shown.position.y - layer.position.y) > 0.5 || abs(shown.opacity - layer.opacity) > 0.02 { between = true }
    }
    if between { foldSteps += 1 }
    if !running {
      link.invalidate()
      foldLink = nil
    }
  }

  /// Sets a frame: springs there while a drag is lifted, lands from where a dropped item was, else jumps.
  private func place(_ view: NSView, _ frame: NSRect, entry: SidebarEntry?) {
    if let entry, let start = landing[entry.id], let parent = view.superview {
      Slide.stop(view)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      view.frame = parent.convert(start, from: self)
      CATransaction.commit()
      Slide.move(view, to: frame)
    } else if isDragging {
      Slide.move(view, to: frame)
    } else if foldingNow || Slide.isMoving(view) {
      // A fold in flight keeps going when something else refreshes the layout.
      Slide.move(view, to: frame, soft: true)
    } else if view.frame != frame {
      Slide.stop(view)
      view.frame = frame
    }
  }

  // MARK: Drag and drop

  private func pointer(_ event: NSEvent, on view: NSView & Liftable, entry: SidebarEntry) {
    let point = convert(event.locationInWindow, from: nil)
    switch event.type {
    case .leftMouseDown:
      guard drag == nil else { return }
      drag = SidebarDrag(entry: entry, view: view, press: point)
    case .leftMouseDragged:
      guard let drag, drag.view === view else { return }
      drag.pointer = point
      if !drag.lifted {
        guard hypot(point.x - drag.press.x, point.y - drag.press.y) >= Self.liftDistance, lift(drag) else { return }
      }
      follow(drag)
    case .leftMouseUp:
      guard let drag, drag.view === view else { return }
      drag.pointer = point
      if !drag.lifted, drag.entry.isFolder {
        self.drag = nil
        delegate?.sidebar(self, perform: .toggleFolder, on: drag.entry)
        return
      }
      if !drag.lifted, pendingClear === drag.entry { clearSelection() }
      pendingClear = nil
      drop(drag, copying: event.modifierFlags.contains(.option))
    default:
      break
    }
  }

  private func lift(_ drag: SidebarDrag) -> Bool {
    // The press may have changed the lists (selecting reloads them); only lift what the view still shows.
    guard shownViews.contains(where: { $0.0 === drag.view && $0.1 === drag.entry }) else {
      self.drag = nil
      return false
    }
    // The pressed view keeps getting the mouse events (AppKit stops sending them to a view that leaves its
    // superview), so it stays put, invisible, and a lifted copy follows the pointer above everything.
    let frame = drag.view.convert(drag.view.bounds, to: self)
    drag.grab = NSPoint(x: drag.press.x - frame.minX, y: drag.press.y - frame.minY)
    drag.lifted = true
    let icon = delegate?.sidebarIcon(for: drag.entry)
    let ghost: NSView & Liftable
    if drag.view is FavoriteTileView {
      let tile = FavoriteTileView()
      tile.show(drag.entry, icon: icon, selected: drag.entry === active)
      ghost = tile
    } else {
      let row = SidebarRowView()
      row.show(drag.entry, icon: icon, selected: drag.entry === active)
      ghost = row
    }
    ghost.frame = frame
    ghost.setLifted(true)
    addSubview(ghost)
    drag.ghost = ghost
    drag.view.alphaValue = 0
    let link = displayLink(target: self, selector: #selector(autoscrollStep(_:)))
    link.add(to: .main, forMode: .common)
    autoscroll = link
    return true
  }

  private func follow(_ drag: SidebarDrag) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    drag.ghost?.setFrameOrigin(NSPoint(x: drag.pointer.x - drag.grab.x, y: drag.pointer.y - drag.grab.y))
    CATransaction.commit()
    retarget(drag)
  }

  /// How far from a folder row's middle a dragged row drops into it.
  private static func folderBand(_ folder: SidebarEntry) -> CGFloat {
    (folder.isOpen ?? true) ? rowHeight / 4 : rowHeight * 0.42
  }

  /// A closed folder a tab is held over springs open after a moment (Finder's spring-loaded folders), so it can be
  /// dropped between the folder's tabs.
  private var springOpen: DispatchWorkItem?
  static let springDelay: TimeInterval = 0.6

  private func retarget(_ drag: SidebarDrag) {
    let target = dropTarget(for: drag)
    guard target != drag.target else { return }
    springOpen?.cancel()
    springOpen = nil
    if case .folder(let id)? = target, let folder = (pinned + today).first(where: { $0.id == id }), !(folder.isOpen ?? true) {
      let work = DispatchWorkItem { [weak self, weak drag] in
        guard let self, let drag, self.drag === drag, drag.target == .folder(id), !(folder.isOpen ?? true) else { return }
        self.delegate?.sidebar(self, perform: .toggleFolder, on: folder)
        drag.target = nil
        self.retarget(drag)
      }
      springOpen = work
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.springDelay, execute: work)
    }
    // Settings › Haptic feedback when reordering tabs: a tick each time the tab finds a new place (not on lifting it,
    // nor when it leaves every place), as Ardia's drag does.
    if drag.placed, target != nil, RaySettings.shared[.tabReorderHaptics] {
      NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
      Self.hapticTicks += 1
    }
    drag.placed = true
    drag.target = target
    needsLayout = true
    layoutSubtreeIfNeeded()
  }

  private func dropTarget(for drag: SidebarDrag) -> SidebarDropTarget? {
    let point = drag.pointer
    guard point.x > -40, point.x < bounds.width + 40 else { return nil }
    let inset = Self.inset
    if point.y < scrollView.frame.minY {
      if drag.entry.isFolder { return nil }
      let others = favorites.filter { $0 !== drag.entry }.count
      let count = others + 1
      let columns = min(count, 4)
      let rows = Int(ceil(Double(count) / Double(columns)))
      let tileWidth = (bounds.width - inset * 2 - CGFloat(columns - 1) * 8) / CGFloat(columns)
      let column = min(max(Int((point.x - inset) / (tileWidth + 8)), 0), columns - 1)
      let row = min(max(Int((point.y - tilesView.frame.minY) / (Self.tileHeight + 8)), 0), rows - 1)
      // Into favorites from elsewhere, they light up as a whole and the tab goes at the end, as in Arc.
      if drag.entry.kind != .favorite { return .favorites(others) }
      return .favorites(min(row * columns + column, others))
    }
    let height = Self.rowHeight
    // Measured from the list's first row (the Space's name sits above it).
    let centre = convert(point, to: content).y - listTop - drag.grab.y + (drag.ghost?.frame.height ?? height) / 2
    let top = centre - height / 2
    let rest = visibleTree(pinned, without: drag.entry)
    let pinnedCount = rest.count
    let restCount = pinned.count - (pinned.filter { $0 === drag.entry }.count
      + pinned.filter { drag.entry.isFolder && isInside($0, drag.entry) }.count)
    // With nothing pinned, the pinned gap opens once the tab reaches the top half of New Tab; while it's open, all
    // of it down to the divider pins (no flicker at the edge).
    // While a gap is open in the pinned rows, the divider sits a row lower; measure against where it shows.
    let pinning: Bool, gapOpen: Bool
    switch drag.target {
    case .pinned: (pinning, gapOpen) = (true, true)
    case .folder: (pinning, gapOpen) = (true, false)
    default: (pinning, gapOpen) = (false, false)
    }
    let slots = pinnedCount + (gapOpen ? 1 : 0)
    let lineY = CGFloat(slots) * height + 12
    let newTabY = slots > 0 ? lineY + 30 - height / 2 : 0
    func index(_ value: CGFloat, _ count: Int) -> Int { min(max(Int((value / height).rounded()), 0), count) }
    let pinLimit = pinnedCount > 0 ? newTabY + height / 2 : pinning ? lineY : height / 2
    if centre < pinLimit {
      // The middle half of an open folder's row drops into it (Crest's band; Ardia uses the middle two thirds); a
      // closed folder's takes nearly all of it, since nothing shows below it to aim between.
      let over = Int(floor(centre / height))
      if over >= 0, over < rest.count, rest[over].entry.isFolder,
         abs(centre - (CGFloat(over) + 0.5) * height) < Self.folderBand(rest[over].entry) {
        return .folder(rest[over].entry.id)
      }
      let gap = index(top, pinnedCount)
      let above = gap > 0 ? rest[gap - 1] : nil
      let below = gap < rest.count ? rest[gap] : nil
      // Between rows the gap can sit at any level the neighbours allow; how far right the tab is picks it.
      let deepest = above.map { $0.entry.isFolder && ($0.entry.isOpen ?? true) ? $0.depth + 1 : $0.depth } ?? 0
      let shallowest = min(below?.depth ?? 0, deepest)
      let wanted = Int((((drag.ghost?.frame.minX ?? 0) - Self.inset) / Self.folderIndent).rounded())
      let depth = min(max(wanted, shallowest), deepest)
      var parent: UUID?
      if depth > 0, let above {
        if above.entry.isFolder && depth == above.depth + 1 {
          parent = above.entry.id
        } else {
          var node: SidebarEntry? = above.entry
          var level = above.depth
          while let current = node, level >= depth {
            node = current.parentID.flatMap { id in pinned.first { $0.id == id } }
            level -= 1
          }
          parent = node?.id
        }
      }
      return .pinned(below?.index ?? restCount, parent: parent)
    }
    return todayTarget(for: drag, at: centre - newTabY - height)
  }

  /// Where a drag lands in Today, `centre` measured from the top of its first row. Today folders are one level: a
  /// tab drops into one (its row's middle half, or between its tabs, as far right as they sit), a folder only between
  /// the top-level rows.
  private func todayTarget(for drag: SidebarDrag, at centre: CGFloat) -> SidebarDropTarget {
    let height = Self.rowHeight
    let rest = visibleTree(today, without: drag.entry)
    let dragged = today.contains { $0 === drag.entry } ? (drag.entry.isFolder ? today.filter { $0 === drag.entry || $0.parentID == drag.entry.id }.count : 1) : 0
    let restCount = today.count - dragged
    let over = Int(floor(centre / height))
    if !drag.entry.isFolder, over >= 0, over < rest.count, rest[over].entry.isFolder,
       abs(centre - (CGFloat(over) + 0.5) * height) < Self.folderBand(rest[over].entry) {
      return .folder(rest[over].entry.id)
    }
    var gap = min(max(Int(((centre - height / 2) / height).rounded()), 0), rest.count)
    if drag.entry.isFolder {
      // Past the tabs of the folder it would land in.
      while gap < rest.count, rest[gap].depth > 0 { gap += 1 }
      return .today(gap < rest.count ? rest[gap].index : restCount, parent: nil)
    }
    let above = gap > 0 ? rest[gap - 1] : nil
    let below = gap < rest.count ? rest[gap] : nil
    let deepest = above.map { $0.entry.isFolder && ($0.entry.isOpen ?? true) ? 1 : $0.depth } ?? 0
    let shallowest = min(below?.depth ?? 0, deepest)
    let wanted = Int((((drag.ghost?.frame.minX ?? 0) - Self.inset) / Self.folderIndent).rounded())
    let depth = min(max(wanted, shallowest), deepest)
    let parent = depth > 0 ? above.flatMap { $0.entry.isFolder ? $0.entry.id : $0.entry.parentID } : nil
    return .today(below?.index ?? restCount, parent: parent)
  }

  @objc private func autoscrollStep(_ link: CADisplayLink) {
    guard let drag, drag.lifted else { return }
    let frame = scrollView.frame
    let y = drag.pointer.y
    guard y >= frame.minY else { return }
    let speed: CGFloat
    if y < frame.minY + Self.scrollEdge {
      speed = -ceil((frame.minY + Self.scrollEdge - y) / 4)
    } else if y > frame.maxY - Self.scrollEdge {
      speed = ceil((y - (frame.maxY - Self.scrollEdge)) / 4)
    } else {
      return
    }
    let clip = scrollView.contentView
    let limit = max(0, content.frame.height - clip.bounds.height)
    let next = min(max(clip.bounds.origin.y + speed, 0), limit)
    guard next != clip.bounds.origin.y else { return }
    clip.scroll(to: NSPoint(x: 0, y: next))
    scrollView.reflectScrolledClipView(clip)
    retarget(drag)
  }

  private func drop(_ drag: SidebarDrag, copying: Bool = false) {
    self.drag = nil
    springOpen?.cancel()
    springOpen = nil
    guard drag.lifted else { return }
    autoscroll?.invalidate()
    autoscroll = nil
    let target = dropTarget(for: drag)
    var frames: [UUID: NSRect] = [:]
    for (view, entry) in shownViews where view !== drag.view {
      guard let parent = view.superview else { continue }
      let frame = view.layer?.animation(forKey: "slide.position") != nil ? view.layer?.presentation()?.frame : nil
      frames[entry.id] = convert(frame ?? view.frame, from: parent)
    }
    frames[drag.entry.id] = drag.ghost?.frame
    drag.ghost?.removeFromSuperview()
    drag.view.alphaValue = 1
    landing = frames
    let together = selection.count > 1 && selection.contains { $0 === drag.entry }
      ? [drag.entry] + selection.filter { $0 !== drag.entry } : []
    if let target {
      if copying, together.isEmpty, !drag.entry.isFolder {
        delegate?.sidebar(self, duplicate: drag.entry, to: target)
      } else if together.isEmpty {
        delegate?.sidebar(self, move: drag.entry, to: target)
      } else {
        clearSelection()
        delegate?.sidebar(self, move: together, to: target)
      }
    }
    pendingShow?()
    needsLayout = true
    layoutSubtreeIfNeeded()
  }

  /// A Space switch while the list is being worked on: a rename keeps what's typed (Done), a dragged row goes back
  /// where it was (nothing moves), so neither lands in the other Space's list.
  func endInteractionsForSpaceSwitch() {
    pendingRename = nil
    for (row, _) in renameRows { row.pressDone() }
    if let drag, drag.entry !== dropPlaceholder {
      self.drag = nil
      springOpen?.cancel()
      springOpen = nil
      autoscroll?.invalidate()
      autoscroll = nil
      drag.ghost?.removeFromSuperview()
      drag.view.alphaValue = 1
      cancelledDrags += 1
      pendingShow?()
      needsLayout = true
    }
  }
  /// Drags a Space switch put back (state log).
  private(set) var cancelledDrags = 0

  // MARK: Drops from elsewhere

  /// A link dragged from a page, a file from Finder or text from anywhere: the same gap a dragged tab opens shows where
  /// it lands, and it opens there as a tab (Arc's; text as a search). Never a tab of Ray's own: those drag by hand.
  private let dropPlaceholder = SidebarEntry(kind: .today, url: "")
  static let droppedTypes: [NSPasteboard.PasteboardType] = [.URL, .fileURL, .string]
  /// At most this many items from one drop.
  static let dropLimit = 20
  /// A drag from elsewhere came over the sidebar (true) or left it, dropped or ended (false): a peeking sidebar stays
  /// out while one is over it.
  var onExternalDrag: ((Bool) -> Void)?
  var hasExternalDrag: Bool { drag?.entry === dropPlaceholder }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    onExternalDrag?(true)
    return externalDragMoved(sender)
  }
  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { externalDragMoved(sender) }
  override func draggingExited(_ sender: NSDraggingInfo?) { endExternalDrag() }
  override func draggingEnded(_ sender: NSDraggingInfo) { endExternalDrag() }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let items = Self.droppedItems(sender.draggingPasteboard)
    return dropItems(items, at: convert(sender.draggingLocation, from: nil))
  }

  private func externalDragMoved(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard !Self.droppedItems(sender.draggingPasteboard).isEmpty else { return [] }
    return showExternalDrag(at: convert(sender.draggingLocation, from: nil)) ? .copy : []
  }

  /// Opens the gap at `point` for a drop from elsewhere; false where nothing can land.
  @discardableResult
  private func showExternalDrag(at point: NSPoint) -> Bool {
    if drag == nil {
      let external = SidebarDrag(entry: dropPlaceholder, view: self, press: point)
      external.lifted = true
      external.grab = NSPoint(x: 0, y: Self.rowHeight / 2)
      drag = external
    }
    guard let drag, drag.entry === dropPlaceholder else { return false }
    drag.pointer = point
    retarget(drag)
    return drag.target != nil
  }

  private func endExternalDrag() {
    guard let drag, drag.entry === dropPlaceholder else { return }
    self.drag = nil
    springOpen?.cancel()
    springOpen = nil
    pendingShow?()
    needsLayout = true
    onExternalDrag?(false)
  }

  /// Opens what was dropped at `point` (the drop itself, and the test command's).
  func dropItems(_ items: [SidebarDroppedItem], at point: NSPoint) -> Bool {
    showExternalDrag(at: point)
    let target = drag.flatMap { $0.entry === dropPlaceholder ? dropTarget(for: $0) : nil }
    endExternalDrag()
    guard let target, !items.isEmpty else { return false }
    return delegate?.sidebar(self, drop: Array(items.prefix(Self.dropLimit)), to: target) ?? false
  }

  /// What a pasteboard holds that the sidebar takes: URLs (files apart), else lines of text.
  static func droppedItems(_ pasteboard: NSPasteboard) -> [SidebarDroppedItem] {
    let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []
    if !urls.isEmpty {
      return urls.prefix(dropLimit).map { $0.isFileURL ? .file($0) : .link($0.absoluteString) }
    }
    guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
          text.count <= 8_192 else { return [] }
    return [.text(text)]
  }

  /// For tests: which view takes a drag at a point in window coordinates with the top left as origin, as AppKit picks
  /// it (`_hitTest:dragTypes:`); nil when none.
  static func debugDragDestination(in window: NSWindow, at point: NSPoint) -> String? {
    #if RAY_TEST_HOOKS
    guard let content = window.contentView else { return nil }
    let location = NSPoint(x: point.x, y: content.bounds.height - point.y)
    let types = Set(droppedTypes)
    // AppKit's choice: the frontmost, deepest shown view under the point registered for one of the drag's types.
    // (Its private `_hitTest:dragTypes:` hung the app when called from here.)
    func target(_ view: NSView, _ point: NSPoint) -> NSView? {
      guard !view.isHidden, view.alphaValue > 0, view.frame.contains(point) else { return nil }
      let local = view.convert(point, from: view.superview)
      for sub in view.subviews.reversed() { if let hit = target(sub, local) { return hit } }
      return Set(view.registeredDraggedTypes).isDisjoint(with: types) ? nil : view
    }
    return target(content, content.superview.map { content.convert(location, to: $0) } ?? location)
      .map { String(describing: type(of: $0)) }
    #else
    return nil
    #endif
  }

  /// For tests: a drop at a point in window coordinates with the top left as origin (`sidebarlist drop`).
  func debugDrop(_ items: [SidebarDroppedItem], atWindowPoint point: NSPoint) -> Bool {
    guard let height = window?.contentView?.bounds.height else { return false }
    layoutSubtreeIfNeeded()
    return dropItems(items, at: convert(NSPoint(x: point.x, y: height - point.y), from: nil))
  }

  private func isInside(_ entry: SidebarEntry, _ folder: SidebarEntry) -> Bool {
    let list = today.contains { $0 === folder } ? today : pinned
    var parent = entry.parentID
    var steps = 0
    while let id = parent, steps < 64 {
      if id == folder.id { return true }
      parent = list.first { $0.id == id }?.parentID
      steps += 1
    }
    return false
  }

  private var shownViews: [(NSView, SidebarEntry)] {
    Array(zip(tiles as [NSView], favorites)) + Array(zip(pinnedRows as [NSView], pinned))
      + Array(zip(todayRows as [NSView], today))
  }

  /// For tests: a click on the sound mark of an entry's row; false when the row shows none.
  func pressSound(of id: UUID) -> Bool {
    guard let row = shownViews.first(where: { $0.1.id == id })?.0 as? SidebarRowView else { return false }
    return row.pressSound()
  }

  /// For tests: a click on the share mark of an entry's row; false when the row shows none.
  func pressShareMark(of id: UUID) -> Bool {
    guard let row = shownViews.first(where: { $0.1.id == id })?.0 as? SidebarRowView else { return false }
    return row.pressShare()
  }

  /// Frames of the tiles and rows in window coordinates with a top-left origin, for tests.
  var debugFrames: [String: String] {
    guard let window, let height = window.contentView?.bounds.height else { return [:] }
    layoutSubtreeIfNeeded()
    var frames: [String: String] = [:]
    for (view, entry) in shownViews {
      let frame = view.convert(view.bounds, to: nil)
      frames[entry.id.uuidString] = String(format: "%.1f,%.1f,%.1f,%.1f", frame.minX, height - frame.maxY, frame.width, frame.height)
    }
    if !favoriteHint.isHidden {
      let frame = favoriteHint.convert(favoriteHint.bounds, to: nil)
      frames["favoriteHint"] = String(format: "%.1f,%.1f,%.1f,%.1f", frame.minX, height - frame.maxY, frame.width, frame.height)
    }
    for (name, glow) in [("favoritesGlow", favoritesGlow)] where !glow.isHidden {
      let frame = glow.convert(glow.bounds, to: nil)
      frames[name] = String(format: "%.1f,%.1f,%.1f,%.1f", frame.minX, height - frame.maxY, frame.width, frame.height)
    }
    frames["hidden"] = shownViews.filter { view, _ in view.isHidden || (view as? SidebarRowView)?.collapsing == true }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["litFolder"] = zip(pinnedRows, pinned).first { $0.0.dropTarget }?.1.id.uuidString ?? ""
    frames["renaming"] = renameRows.first { $0.0.isRenaming }?.1.id.uuidString ?? ""
    frames["renameLook"] = renameRows.lazy.compactMap { $0.0.renameLook }.first ?? ""
    if let done = renameRows.lazy.compactMap({ $0.0.doneButtonFrame }).first {
      frames["renameDone"] = String(format: "%.1f,%.1f,%.1f,%.1f", done.minX, height - done.maxY, done.width, done.height)
    }
    frames["hoveredTile"] = zip(tiles, favorites).first { $0.0.hovered }?.1.id.uuidString ?? ""
    frames["hoverShown"] = zip(tiles, favorites).filter { $0.0.hoverShown }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["tileRing"] = zip(tiles, favorites).filter { $0.0.ringShown }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["foldSteps"] = String(foldSteps)
    frames["reduceMotion"] = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? "1" : "0"
    frames["collapsing"] = zip(pinnedRows, pinned).filter { $0.0.collapsing }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["folding"] = foldLink == nil ? "0" : "1"
    frames["toggleShown"] = toggleButton.isHidden ? "0" : "1"
    frames["closeOverTitle"] = zip(pinnedRows + todayRows, pinned + today).filter { $0.0.closeOverlapsTitle }
      .map { $0.1.id.uuidString }.joined(separator: ",")
    frames["rowRadius"] = String(format: "%.0f", SidebarRowView.fillRadius)
    frames["iconsOffGrid"] = shownViews.filter { view, _ in
      guard !view.isHidden else { return false }
      let icon = (view as? SidebarRowView)?.iconView ?? (view as? FavoriteTileView)?.iconView
      return icon.map { PixelGrid.offGrid($0) > 0.01 } ?? false
    }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["shareMarks"] = shownViews.compactMap { view, entry in
      ((view as? SidebarRowView)?.shareShown ?? (view as? FavoriteTileView)?.shareShown).map { "\(entry.id.uuidString)=\($0.rawValue)" }
    }.sorted().joined(separator: "|")
    frames["sounds"] = shownViews.compactMap { view, entry in
      ((view as? SidebarRowView)?.soundShown ?? (view as? FavoriteTileView)?.soundShown).map { "\(entry.id.uuidString)=\($0.rawValue)" }
    }.sorted().joined(separator: "|")
    frames["fadedIcons"] = shownViews.filter { view, _ in
      (view as? SidebarRowView)?.iconFaded ?? (view as? FavoriteTileView)?.iconFaded ?? false
    }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["faded"] = zip(pinnedRows, pinned).filter { $0.0.alphaValue < 1 && !$0.0.isHidden && !$0.0.collapsing }
      .map { $0.1.id.uuidString }.joined(separator: ",")
    frames["chevrons"] = zip(pinnedRows, pinned).filter { $0.1.isFolder }
      .map { "\($0.1.id.uuidString)=\($0.0.chevronTip)" }.joined(separator: "|")
    frames["hoverFades"] = String(FavoriteTileView.fadesStarted)
    frames["tilesTracked"] = tiles.allSatisfy { tile in tile.trackingAreas.contains { $0.owner === tile } } ? "1" : "0"
    frames["alive"] = shownViews.filter { view, _ in
      (view as? SidebarRowView)?.residency.showsDot ?? (view as? FavoriteTileView)?.residency.showsDot ?? false
    }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["newTab"] = {
      let frame = newTabRow.convert(newTabRow.bounds, to: nil)
      return String(format: "%.1f,%.1f,%.1f,%.1f", frame.minX, height - frame.maxY, frame.width, frame.height)
    }()
    return frames
  }

  /// For tests: each folder row's icon (its colour, glyph and state), and the springs its flaps have run.
  var debugFolderIcons: [String: Any] {
    var icons: [String: Any] = [:]
    for (row, entry) in zip(pinnedRows + todayRows, pinned + today) where entry.isFolder {
      // How far the icon's body sits from the row's middle, in points (the row is flipped, the icon isn't).
      let body = row.folderIcon.convert(row.folderIcon.bodyCenter, to: row)
      let offset = ((body.y - row.bounds.midY) * 100).rounded() / 100
      icons[entry.id.uuidString] = row.folderIcon.debug.merging(["title": row.debugTitle, "bodyOffset": offset]) { first, _ in first }
    }
    return ["rows": icons, "springs": FolderIconView.springsStarted]
  }

  /// For tests: what the tracking areas would report with the pointer at a point (window coordinates, top-left origin).
  func debugHover(at point: NSPoint) {
    guard let window, let height = window.contentView?.bounds.height else { return }
    layoutSubtreeIfNeeded()
    for tile in tiles {
      let frame = tile.convert(tile.bounds, to: nil)
      let inside = point.x >= frame.minX && point.x < frame.maxX && point.y >= height - frame.maxY && point.y < height - frame.minY
      tile.setHovered(inside)
    }
    for row in pinnedRows + todayRows where !row.isHidden {
      let frame = row.convert(row.bounds, to: nil)
      row.setHovered(point.x >= frame.minX && point.x < frame.maxX && point.y >= height - frame.maxY && point.y < height - frame.minY)
    }
  }

  /// For tests: a click on the open rename field's Done button.
  func debugPressRenameDone() -> Bool {
    guard let row = renameRows.first(where: { $0.0.isRenaming })?.0 else { return false }
    row.pressDone()
    return true
  }

  private func clicked(_ entry: SidebarEntry, part: SidebarRowView.Part) {
    // A folder opens or closes on release, so pressing one to drag it doesn't toggle it.
    if entry.isFolder { return }
    if select(entry, with: NSApp.currentEvent?.modifierFlags ?? []) { return }
    // Pressing one of several selected tabs may start dragging them all: the selection stays until the release.
    if selection.count > 1, selection.contains(where: { $0 === entry }) {
      pendingClear = entry
      delegate?.sidebar(self, select: entry)
      return
    }
    if part == .icon, entry.isAwayFromPinned, entry.isLive {
      delegate?.sidebar(self, perform: .backToPinned, on: entry)
    } else {
      select(entry)
    }
  }

  private func select(_ entry: SidebarEntry) {
    clearSelection()
    delegate?.sidebar(self, select: entry)
  }

  // MARK: Selection

  /// Tabs picked with ⌘-click or ⇧-click, as in Arc, in sidebar order: empty unless two or more are.
  private(set) var selection: [SidebarEntry] = []
  /// Where a ⇧-click range starts: the last tab ⌘- or plain-clicked (else the active one).
  private var selectionAnchor: SidebarEntry?
  /// A selected tab pressed without a modifier: released without a drag, the selection ends.
  private var pendingClear: SidebarEntry?

  private func isSelected(_ entry: SidebarEntry) -> Bool {
    entry === active || selection.contains { $0 === entry }
  }

  /// ⌘-click adds or takes out a tab (the active one counts as picked), ⇧-click picks the shown tabs from the anchor
  /// to it. Neither switches tabs. Returns whether the click was one of those.
  @discardableResult
  func select(_ entry: SidebarEntry, with flags: NSEvent.ModifierFlags) -> Bool {
    let flags = flags.intersection([.command, .shift])
    guard !flags.isEmpty, !entry.isFolder, entry.kind != .favorite else { return false }
    let tabs = (visibleTree(pinned, without: nil) + visibleTree(today, without: nil)).map(\.entry).filter { !$0.isFolder }
    var picked = selection.isEmpty ? [active].compactMap { $0 }.filter { a in tabs.contains { $0 === a } } : selection
    if flags.contains(.shift) {
      let anchor = selectionAnchor.flatMap { a in tabs.firstIndex { $0 === a } }
        ?? active.flatMap { a in tabs.firstIndex { $0 === a } } ?? 0
      guard let to = tabs.firstIndex(where: { $0 === entry }) else { return true }
      let range = Array(tabs[min(anchor, to)...max(anchor, to)])
      picked = flags.contains(.command) ? picked + range.filter { r in !picked.contains { $0 === r } } : range
    } else if let at = picked.firstIndex(where: { $0 === entry }) {
      picked.remove(at: at)
      selectionAnchor = entry
    } else {
      picked.append(entry)
      selectionAnchor = entry
    }
    selection = tabs.filter { t in picked.contains { $0 === t } }
    if selection.count < 2 { selection = [] }
    showSelection()
    return true
  }

  func clearSelection() {
    selectionAnchor = nil
    guard !selection.isEmpty else { return }
    selection = []
    showSelection()
  }

  /// Rows' highlight and menus after the selection changed.
  private func showSelection() {
    for (row, entry) in zip(pinnedRows + todayRows, pinned + today) where !entry.isFolder {
      row.setSelected(isSelected(entry))
    }
    delegate?.sidebarSelectionChanged(self)
  }

  /// The menu for a right-click on one of several selected tabs: what applies to all of them, in the single tab's
  /// menu's order.
  private func selectionMenu(_ entries: [SidebarEntry]) -> NSMenu {
    let menu = NSMenu()
    func item(_ title: String, _ action: SidebarRowAction) -> NSMenuItem {
      let item = NSMenuItem(title: title, action: #selector(selectionAction(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = SelectionChoice(action: action, entries: entries)
      return item
    }
    let count = entries.count
    let copy = item("Copy \(count) Links", .copyLinks)
    copyLinkKey(copy)
    menu.addItem(copy)
    menu.addItem(.separator())
    menu.addItem(item("New Folder with \(count) Tabs", .newFolder))
    menu.addItem(item("Duplicate \(count) Tabs", .duplicate))
    let move = NSMenuItem(title: "Move to", action: nil, keyEquivalent: "")
    move.submenu = moveMenu(for: entries, item)
    menu.addItem(move)
    menu.addItem(.separator())
    menu.addItem(item("Close \(count) Tabs", .close))
    return menu
  }

  @objc private func selectionAction(_ item: NSMenuItem) {
    guard let choice = item.representedObject as? SelectionChoice else { return }
    clearSelection()
    delegate?.sidebar(self, perform: choice.action, onAll: choice.entries)
  }

  // MARK: Row menus

  /// A row's menu, in Arc's order and words: the link (Copy Link, Share), the row itself (icon, name, sound, its
  /// pinned page), copies and moves (Duplicate, Move to), then what removes it. A folder's: Share Folder…, what it
  /// holds, its look, Duplicate and Move to, Delete. Ray's own items sit where Arc would put them: Add to Favorites
  /// by Duplicate, Close Tab under Remove Pin, Colour by Rename (Today folders are Chrome tab groups), New Tab in
  /// Folder and Close Tabs on Today folders.
  private func menu(for entry: SidebarEntry) -> NSMenu {
    if selection.count > 1, selection.contains(where: { $0 === entry }) { return selectionMenu(selection) }
    let menu = NSMenu()
    menu.autoenablesItems = false
    func item(_ title: String, _ action: SidebarRowAction, enabled: Bool = true) -> NSMenuItem {
      let item = NSMenuItem(title: title, action: #selector(menuAction(_:)), keyEquivalent: "")
      item.target = self
      item.isEnabled = enabled
      item.representedObject = RowMenuChoice(action: action, entry: entry)
      return item
    }
    @discardableResult
    func add(_ title: String, _ action: SidebarRowAction, enabled: Bool = true) -> NSMenuItem {
      let made = item(title, action, enabled: enabled)
      menu.addItem(made)
      return made
    }
    func addSubmenu(_ title: String, _ submenu: NSMenu) {
      let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
      holder.submenu = submenu
      menu.addItem(holder)
    }
    func addMove() { addSubmenu("Move to", moveMenu(for: [entry]) { item($0, $1) }) }

    if entry.isFolder {
      let inToday = today.contains { $0 === entry }
      let links = contents(of: entry).filter { !$0.isFolder && !$0.currentURL.isEmpty }
      add("Share Folder…", .shareFolder, enabled: !links.isEmpty)
      menu.addItem(.separator())
      if inToday { add("New Tab in Folder", .newTabInFolder) } else { add("New Nested Folder…", .newNestedFolder) }
      add("Copy All Links", .copyLinks, enabled: !links.isEmpty)
      menu.addItem(.separator())
      add("Change Icon…", .changeIcon)
      add("Rename…", .renameFolder)
      let colours = NSMenu()
      for color in [nil] + FolderLook.colors.map(Optional.some) {
        let choice = item(FolderLook.title(color), .setColor(color))
        choice.image = FolderLook.swatch(color)
        choice.state = entry.color == color ? .on : .off
        colours.addItem(choice)
      }
      addSubmenu("Colour", colours)
      menu.addItem(.separator())
      add("Duplicate", .duplicate)
      addMove()
      menu.addItem(.separator())
      if inToday { add("Close Tabs", .closeFolderTabs) }
      add("Delete", .deleteFolder)
      return menu
    }

    let copy = add("Copy Link", .copyLinks, enabled: !entry.currentURL.isEmpty)
    copyLinkKey(copy)
    menu.addItem(shareItem(for: [entry]))
    menu.addItem(.separator())
    add("Change Icon…", .changeIcon)
    add("Rename…", .renameFolder)
    if entry.customTitle != nil {
      let item = NSMenuItem(title: "Use Page Title", action: #selector(usePageTitle(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = entry
      menu.addItem(item)
    }
    // Arc's Mute: greyed while the tab is silent, Unmute while it's muted.
    let muted = entry.isLive && entry.tab?.muted == true
    add(muted ? "Unmute" : "Mute", .toggleMute, enabled: muted || entry.isLive && entry.tab?.audible == true)
    if entry.kind != .today {
      let word = entry.kind == .favorite ? "Favorite" : "Pinned"
      let page = NSMenu()
      page.autoenablesItems = false
      if entry.isAwayFromPinned { page.addItem(item("Back to \(word) URL", .backToPinned)) }
      page.addItem(item("Replace \(word) URL with Current", .replacePinnedURL,
                        enabled: entry.isLive && !entry.currentURL.isEmpty && entry.currentURL != entry.pinnedURL))
      page.addItem(item("Edit…", .editPinnedURL))
      addSubmenu("Edit \(word) Page", page)
    }
    menu.addItem(.separator())
    add("Duplicate", .duplicate)
    if entry.kind != .favorite { add("Add to Favorites", .addToFavorites) }
    addMove()
    menu.addItem(.separator())
    switch entry.kind {
    case .pinned:
      add("Remove Pin", .unpin)
      if entry.isLive { add("Close Tab", .unload) }
    case .favorite:
      add("Remove from Favorites", .removeFromFavorites)
      if entry.isLive { add("Close Tab", .unload) }
    default:
      add("Close Tab", .close)
    }
    return menu
  }

  /// Copy Link answers to Copy URL's key as the main menu has it now (⇧⌘C by default; Settings › Shortcuts moves it).
  private func copyLinkKey(_ item: NSMenuItem) {
    guard let main = MenuShortcuts.command("copyURL")?.item else { return }
    item.keyEquivalent = main.keyEquivalent
    item.keyEquivalentModifierMask = main.keyEquivalentModifierMask
  }

  /// Share ›: macOS's share menu for the tabs' links.
  private func shareItem(for entries: [SidebarEntry]) -> NSMenuItem {
    let urls = entries.compactMap { URL(string: $0.currentURL) }.filter { $0.scheme != nil }
    guard !urls.isEmpty else {
      let item = NSMenuItem(title: "Share", action: nil, keyEquivalent: "")
      item.isEnabled = false
      return item
    }
    let item = NSSharingServicePicker(items: urls).standardShareMenuItem
    item.title = "Share"
    return item
  }

  /// Move to ›: Pinned and Today (each unless it's already there, at the top), a new folder (tabs), then every
  /// folder it can go into, Today's then the pinned ones with nested ones indented, as the old Add to Folder did.
  private func moveMenu(for entries: [SidebarEntry], _ item: (String, SidebarRowAction) -> NSMenuItem) -> NSMenu {
    let menu = NSMenu()
    let single = entries.count == 1 ? entries[0] : nil
    let folder = single?.isFolder == true
    let topPinned = single.map { one in one.parentID == nil && pinned.contains { $0 === one } } ?? false
    let topToday = single.map { one in one.parentID == nil && today.contains { $0 === one } } ?? false
    if !topPinned {
      menu.addItem(item("Pinned", .moveToPinned))
    }
    if !topToday {
      menu.addItem(item("Today", .moveToToday))
    }
    if single != nil, !folder { menu.addItem(item("New Folder", .newFolder)) }
    // Today folders are one level: only tabs go into one.
    let todayChoices = folder ? [] : today.filter { $0.isFolder && $0.id != single?.parentID }
    let pinnedChoices = pinned.filter { candidate in
      candidate.isFolder && candidate.id != single?.parentID
        && single.map { $0 !== candidate && !isInside(candidate, $0) } ?? true
    }
    let sections = [("Today", todayChoices), ("Pinned", pinnedChoices)].filter { !$0.1.isEmpty }
    defer {
      let others = spaceChoices(item, for: entries)
      if !others.isEmpty {
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Spaces"))
        others.forEach(menu.addItem)
      }
    }
    for (name, choices) in sections {
      menu.addItem(.separator())
      if sections.count > 1 { menu.addItem(.sectionHeader(title: name)) }
      for choice in choices {
        let made = item(folderName(choice), .moveToFolder(choice.id))
        made.image = FolderLook.swatch(choice.color)
        made.indentationLevel = min(depthOf(choice), 8)
        menu.addItem(made)
      }
    }
    return menu
  }

  /// Everything inside a folder, nested folders' contents too, in sidebar order.
  private func contents(of folder: SidebarEntry) -> [SidebarEntry] {
    (today.contains { $0 === folder } ? today : pinned).filter { isInside($0, folder) }
  }

  @objc private func usePageTitle(_ item: NSMenuItem) {
    guard let entry = item.representedObject as? SidebarEntry else { return }
    delegate?.sidebar(self, name: entry, as: "")
  }

  /// For tests: the titles of an entry's context menu, separators as "-", a submenu's after its title as "a > b|c",
  /// a greyed item with "~" before it, an item's key after it in brackets ("Copy Link [shift+cmd+c]").
  func debugMenuTitles(for entry: SidebarEntry) -> [String] {
    func title(_ item: NSMenuItem) -> String {
      if item.isSeparatorItem { return "-" }
      var text = (item.isEnabled ? "" : "~") + item.title
      if let key = KeyCombo(item: item) { text += " [\(key.text)]" }
      return text
    }
    return menu(for: entry).items.map { item in
      guard let sub = item.submenu, item.title != "Share" else { return title(item) }
      return title(item) + " > " + sub.items.map(title).joined(separator: "|")
    }
  }

  /// For tests: what a context menu item does, as choosing it would (`rowmenu <id> press <title>`; a submenu's item
  /// as "Move to > Today"). Returns whether there was such an item.
  func debugPressMenuItem(_ path: String, for entry: SidebarEntry) -> Bool {
    var items = menu(for: entry).items
    var found: NSMenuItem?
    for part in path.components(separatedBy: " > ") {
      guard let item = items.first(where: { $0.title == part && !$0.isSeparatorItem }) else { return false }
      found = item
      items = item.submenu?.items ?? []
    }
    guard let found, found.isEnabled, let action = found.action, found.submenu == nil else { return false }
    return NSApp.sendAction(action, to: found.target, from: found)
  }

  /// A folder's name as rows and menus show it: an unnamed one (a tab group an extension didn't name) by its tabs.
  func folderName(_ folder: SidebarEntry) -> String {
    if !folder.title.isEmpty { return folder.title }
    let count = (pinned + today).filter { $0.parentID == folder.id && !$0.isFolder }.count
    return count == 1 ? "1 tab" : "\(count) tabs"
  }

  @objc private func menuAction(_ item: NSMenuItem) {
    guard let choice = item.representedObject as? RowMenuChoice else { return }
    if case .renameFolder = choice.action {
      beginRename(choice.entry)
      return
    }
    delegate?.sidebar(self, perform: choice.action, on: choice.entry)
  }

  private func depthOf(_ entry: SidebarEntry) -> Int {
    let list = today.contains { $0 === entry } ? today : pinned
    var depth = 0
    var parent = entry.parentID
    while let id = parent, let folder = list.first(where: { $0.id == id }), depth < 64 {
      depth += 1
      parent = folder.parentID
    }
    return depth
  }

  @objc private func toggle() { delegate?.sidebarToggle(self) }
  @objc private func back() { delegate?.sidebarBack(self) }
  @objc private func forward() { delegate?.sidebarForward(self) }
  @objc private func reload() { delegate?.sidebarReload(self) }
  @objc private func showDownloads() { delegate?.sidebarDownloads(self, anchor: downloadsButton) }

  /// The downloads button is always in the footer; while files are coming in, a ring around it fills with their
  /// progress.
  func setDownloads(progress: Double?) {
    downloadsRing.strokeColor = ProfileColor.accent.cgColor
    downloadsRing.isHidden = progress == nil
    downloadsRing.strokeEnd = CGFloat(progress ?? 0)
  }

  var downloadsAnchor: NSView { downloadsButton }
  /// The back or forward button, for its history list.
  func historyButton(forward: Bool) -> HistoryButton? { (forward ? forwardButton : backButton) as? HistoryButton }

  var bookmarksAnchor: NSView { downloadsButton }
  /// How far the Space icons' middle sits from the sidebar's (tests: centred is 0).
  var spaceDockOffset: CGFloat { spaceDock.frame.midX - bounds.midX }

  /// The footer's +: Arc's menu (New Space…, New Folder, New Tab).
  @objc private func newSpace() {
    let menu = NSMenu()
    for (title, action) in [("New Space…", #selector(menuNewSpace)), ("New Folder", #selector(menuNewFolder)),
                            ("New Tab", #selector(menuNewTab))] {
      let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
      item.target = self
      menu.addItem(item)
    }
    if TestEnvironment.isTestBuild { return menuNewSpace() }
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: newSpaceButton.bounds.height + 4), in: newSpaceButton)
  }
  @objc private func menuNewSpace() { delegate?.sidebarNewSpace(self) }
  @objc private func menuNewFolder() { NSApp.sendAction(#selector(AppController.newFolder(_:)), to: nil, from: self) }
  @objc private func menuNewTab() { delegate?.sidebarNewTab(self) }

  /// The Library sheet (`LibrarySheetView`), slid up out of the footer over the list; nil when closed. Setting it
  /// slides the new one up on the sidebar's spring; nil slides the shown one back down behind the footer.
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
  private let libraryClip = LibraryClipView()
  private var leavingSheet: LibrarySheetView?
  private lazy var librarySpring = Spring(value: 0, response: Spring.response, dampingRatio: 0.9) { [weak self] _ in
    self?.layoutLibrary()
  }
  /// How far out the sheet is (0 behind the footer, 1 up), for the state log.
  var libraryProgress: CGFloat { librarySpring.value }

  /// On the spring, or at once when nothing would see it move (Reduce Motion, a window off screen).
  private func slideLibrary(to target: CGFloat) {
    let seen = window?.occlusionState.contains(.visible) == true
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !seen {
      librarySpring.jump(to: target)
    } else {
      librarySpring.animate(to: target, in: self)
    }
  }

  /// Where the Library sits: the sidebar's whole width, its bottom on the footer's top, a fixed height (at most 440 pt).
  var libraryFrame: NSRect {
    let bottom = downloadsButton.frame.minY - 4
    let height = min(440, max(160, bottom - contentTop))
    return NSRect(x: 0, y: bottom - height, width: bounds.width, height: height).integral
  }

  private func layoutLibrary() {
    libraryClip.frame = libraryFrame
    let size = libraryClip.bounds.size
    let progress = librarySpring.value
    let y = (size.height * (1 - progress)).rounded()
    let height = size.height + LibrarySheetView.radius
    librarySheet?.frame = NSRect(x: 0, y: y, width: size.width, height: height)
    leavingSheet?.frame = NSRect(x: 0, y: y, width: size.width, height: height)
    if librarySheet == nil, progress <= 0.001, librarySpring.target == 0 {
      leavingSheet?.removeFromSuperview()
      leavingSheet = nil
      libraryClip.isHidden = true
    }
  }

  /// New Space's and Edit Space's form, over the list from under the address field to above the footer.
  var spaceForm: NSView? {
    didSet {
      oldValue?.removeFromSuperview()
      if let spaceForm { addSubview(spaceForm) }
      needsLayout = true
    }
  }

  /// Where the list's rows start in the scrolled content: under the Space's name when it shows.
  private var listTop: CGFloat { spaceHeader.isHidden ? 0 : SpaceHeaderView.height + 2 }

  /// New Space's panel hangs from the footer's +; Edit Space…'s from the Space's icon when it shows.
  var newSpaceAnchor: NSView { newSpaceButton }
  func spaceAnchor(_ index: Int) -> NSView? { spaceDock.isHidden ? nil : spaceDock.cell(index) }

  // MARK: Spaces

  /// The Space on screen, every Space (the footer's icons) and where it sits among them.
  private(set) var shownSpace: SidebarSpace?
  private(set) var spaces: [SidebarSpace] = []
  private(set) var spaceIndex = 0
  private var previousSpaceIndex: Int?
  /// A swipe ended on another Space and already shows it: the switch that follows doesn't slide again.
  private var swipeLanded = false
  private lazy var slideSpring = Spring(value: 0, response: SpaceSlide.response, dampingRatio: SpaceSlide.damping) {
    [weak self] value in self?.slideMoved(value)
  }
  private var slideTarget: (from: Int, to: Int)?
  /// A finished slide: what it does once it settles (a swipe's commit or its return).
  private var slideDone: ((Bool) -> Void)?
  /// For the state log: slides started, swipes committed and cancelled, frames drawn part way.
  private(set) var slideCount = 0
  private(set) var swipeCommits = 0
  private(set) var swipeCancels = 0
  var slideSteps: Int { slideView.steps }
  var isSliding: Bool { !slideView.isHidden }
  var spaceHeaderTitle: String { spaceHeader.isHidden ? "" : spaceHeader.title }
  var spaceDockShown: Bool { !spaceDock.isHidden }
  func spaceCellFrame(_ index: Int) -> NSRect? { spaceDock.cellFrame(index) }
  func pressSpaceCell(_ index: Int) -> Bool { spaceDock.press(index) }

  private func currentShot() -> SpaceSlide.Shot? {
    layoutSubtreeIfNeeded()
    // Rows made or changed for this list haven't drawn yet: a picture of their layers would be blank (the owner's
    // recording: the new Space's pinned rows missing until the slide ended).
    content.layoutSubtreeIfNeeded()
    content.displayIfNeeded()
    // AppKit draws a layer-backed view's layer at the next commit, not in displayIfNeeded: ask each layer now.
    func draw(_ layer: CALayer) {
      layer.layoutIfNeeded()
      layer.displayIfNeeded()
      layer.sublayers?.forEach(draw)
    }
    content.layer.map(draw)
    // The whole page: the favorites and the list's visible part, as they are on screen (the owner's recording: the
    // favorites popped and the old list sat at the wrong height while only the list slid).
    let region = pageRegion
    var parts: [(view: NSView, at: NSPoint, visible: NSRect)] = []
    if !tilesView.isHidden, tilesView.frame.height > 0 {
      parts.append((tilesView, NSPoint(x: tilesView.frame.minX, y: tilesView.frame.minY - region.minY), tilesView.bounds))
    }
    parts.append((content, NSPoint(x: scrollView.frame.minX, y: scrollView.frame.minY - region.minY),
                  scrollView.documentVisibleRect))
    let shot = SpaceSlide.page(parts, size: region.size, scale: PixelGrid.scale(of: self))
    if let shot { lastBlankBands = shot.blankBands }
    return shot
  }

  /// For the state log: rows the last picture of a list had nothing drawn in (should be none).
  private(set) var lastBlankBands = 0

  /// Slides from a picture of the list that left to the list now laid out (a click on a Space's icon, ⌃1–9).
  private func slide(from old: SpaceSlide.Shot, forward: Bool) {
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return }
    startSlide(old, incoming: true, direction: forward ? 1 : -1)
    slideTarget = nil
    slideSpring.jump(to: 0)
    slideRunning = true
    slideSpring.animate(to: 1, in: self)
  }

  private var slideRunning = false

  /// `incoming`: the list now laid out comes in as itself, each row's frame moved per frame (AppKit's own geometry,
  /// which it keeps: a picture of rows made for the switch came out blank, the owner's recording, 2026-11-25, and
  /// AppKit undoes layer transforms on a view's layer). A rubber band has none: the picture alone moves.
  private func startSlide(_ old: SpaceSlide.Shot, incoming: Bool, direction: CGFloat) {
    restoreIncoming()
    slideCount += 1
    slideView.frame = pageRegion
    slideView.isHidden = false
    slideView.begin(from: old, to: nil, direction: direction)
    scrollView.alphaValue = incoming ? 1 : 0
    tilesView.alphaValue = incoming ? 1 : 0
    guard incoming else { return }
    layoutSubtreeIfNeeded()
    let visible = scrollView.documentVisibleRect
    var index = 0
    incomingRows = content.subviews
      .filter { !$0.isHidden && $0.alphaValue > 0.01 && $0.frame.intersects(visible) }
      .sorted { $0.frame.minY < $1.frame.minY }
      .map { view in
        let header = view === spaceHeader
        if !header { index += 1 }
        return (view, view.frame.origin, header ? 0 : index, header)
      }
    incomingTiles = tilesView.isHidden ? nil : tilesView.frame.origin
    moveIncoming(progress: 0)
  }

  /// The incoming list's rows while a slide runs: each with where it lands, its place below the name, and the name.
  private var incomingRows: [(view: NSView, home: NSPoint, index: Int, header: Bool)] = []

  /// Where the incoming favorites land, while a slide moves them with the rows (nil: not sliding).
  private var incomingTiles: NSPoint?

  /// The page a Space switch slides: from the favorites' top to the list's bottom, the sidebar's width.
  private var pageRegion: NSRect {
    NSRect(x: 0, y: contentTop, width: bounds.width, height: max(0, scrollView.frame.maxY - contentTop))
  }

  private func moveIncoming(progress value: CGFloat) {
    guard !incomingRows.isEmpty || incomingTiles != nil else { return }
    let width = slideView.bounds.width
    let distance = (1 - value) * slideView.direction
    if let home = incomingTiles {
      tilesView.setFrameOrigin(NSPoint(x: (home.x + distance * width).rounded(), y: home.y))
    }
    for row in incomingRows {
      let x = row.header ? distance * width * SpaceSlide.headerSpeed
        : distance * width + distance * CGFloat(row.index) * SpaceSlide.trail
      row.view.setFrameOrigin(NSPoint(x: (row.home.x + x).rounded(), y: row.home.y))

    }
  }

  private func restoreIncoming() {
    if let home = incomingTiles { tilesView.setFrameOrigin(home) }
    incomingTiles = nil
    for row in incomingRows {
      row.view.setFrameOrigin(row.home)
      if row.header { row.view.alphaValue = 1 }
    }
    incomingRows = []
  }

  private func slideMoved(_ value: CGFloat) {
    slideView.set(progress: value)
    moveIncoming(progress: value)
    if let target = slideTarget { delegate?.sidebar(self, slideFrom: target.from, to: target.to, progress: value) }
    guard slideRunning, !slideSpring.isMoving, swipe == nil else { return }
    endSlide(landed: value >= 0.5)
  }

  /// A running slide (not a swipe under the fingers) jumps to its end and cleans up.
  private func settleSlideNow() {
    guard !slideView.isHidden, swipe == nil else { return }
    settledEarly += 1
    slideSpring.jump(to: slideSpring.target)
    if !slideView.isHidden { endSlide(landed: slideSpring.value >= 0.5) }
    layoutSubtreeIfNeeded()
  }

  /// For the state log: slides cut short by the next switch.
  private(set) var settledEarly = 0

  private func endSlide(landed: Bool) {
    slideRunning = false
    restoreIncoming()
    slideView.isHidden = true
    slideView.clear()
    tilesView.alphaValue = 1
    scrollView.alphaValue = 1
    let done = slideDone
    slideDone = nil
    slideTarget = nil
    done?(landed)
  }

  // Two fingers across the sidebar change Space (Arc's): the list follows them 1:1, then springs onto a Space with the
  // speed they let go at. A gesture stays the list's until it has moved 6 pt and clearly sideways (1.3 times its
  // vertical travel, Circa's probation); until then its events scroll the list as usual, and vertical travel keeps it
  // the list's. Past the first or last Space the list stretches and comes back (rubber band, Circa's, Phi's and Open Arc's). It
  // lands past half way, or on a flick (500 pt/s over the last 0.1 s, 12 pt moved); a flick back cancels.
  private struct Swipe {
    let from: Int
    var to: Int?
    var travel: CGFloat = 0
    var samples: [(time: TimeInterval, travel: CGFloat)] = []
    var old: SpaceSlide.Shot?
    let saved: (favorites: [SidebarEntry], pinned: [SidebarEntry], today: [SidebarEntry], active: SidebarEntry?)
    /// No Space that way: the list only stretches.
    var edge = false
  }
  private var swipe: Swipe?
  /// A gesture not decided yet: its travel so far (absolute sideways and vertical, and signed sideways).
  private var probe: (dx: CGFloat, dy: CGFloat, fingers: CGFloat)?
  /// The gesture has momentum events coming that belong to a swipe (they're swallowed, never a second swipe).
  private var swipeOwnsMomentum = false
  static let swipeProbe: CGFloat = 6
  static let swipeFlick: CGFloat = 500
  static let swipeReverse: CGFloat = 250

  override func scrollWheel(with event: NSEvent) {
    if spaceSwipe(event) { return }
    super.scrollWheel(with: event)
  }

  /// Takes a scroll event if it belongs to a sideways swipe; false hands it to the list.
  func spaceSwipe(_ event: NSEvent) -> Bool {
    guard !isPrivate, spaces.count > 1, event.hasPreciseScrollingDeltas else { return false }
    if !event.momentumPhase.isEmpty { return swipeOwnsMomentum }
    let fingers = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
    switch event.phase {
    case .began, .changed:
      if event.phase == .began {
        swipeOwnsMomentum = false
        probe = isDragging || slideSpring.isMoving || swipe != nil ? nil : (0, 0, 0)
      }
      if swipe != nil {
        updateSwipe(by: fingers, at: event.timestamp)
        return true
      }
      guard var seen = probe else { return false }
      seen.dx += abs(event.scrollingDeltaX)
      seen.dy += abs(event.scrollingDeltaY)
      seen.fingers += fingers
      if seen.dy >= 12 || seen.dy > seen.dx && seen.dy >= 4 {
        probe = nil
        return false
      }
      probe = seen
      guard seen.dx >= Self.swipeProbe, seen.dx >= seen.dy * 1.3 else { return false }
      probe = nil
      swipeOwnsMomentum = true
      beginSwipe()
      updateSwipe(by: seen.fingers, at: event.timestamp)
      return true
    case .ended, .cancelled:
      probe = nil
      guard swipe != nil else { return false }
      finishSwipe(cancelled: event.phase == .cancelled, at: event.timestamp)
      return true
    default:
      return swipe != nil
    }
  }

  private func beginSwipe() {
    swipe = Swipe(from: spaceIndex, saved: (favorites, pinned, today, active))
  }

  /// Sideways speed now, in points per second towards `sign` (the last 0.1 s of samples).
  private func swipeSpeed(_ swipe: Swipe) -> CGFloat {
    guard let first = swipe.samples.first, let last = swipe.samples.last, last.time - first.time > 0.005 else { return 0 }
    return (last.travel - first.travel) / CGFloat(last.time - first.time)
  }

  private func updateSwipe(by fingers: CGFloat, at time: TimeInterval) {
    guard var swipe else { return }
    swipe.travel += fingers
    swipe.samples.append((time, swipe.travel))
    swipe.samples.removeAll { time - $0.time > 0.1 }
    // Fingers moving left bring in the Space to the right, as pages turn.
    let wanted = swipe.travel < 0 ? swipe.from + 1 : swipe.from - 1
    if swipe.to == nil, !swipe.edge, abs(swipe.travel) > 2 {
      swipe.old = currentShot()
      if spaces.indices.contains(wanted), let lists = delegate?.sidebarSpaceLists(self, index: wanted) {
        shownSpace = lists.space
        spaceHeader.show(lists.space)
        showLists(favorites: lists.favorites, pinned: lists.pinned, today: lists.today, active: lists.active)
        scrollView.contentView.scroll(to: .zero)
        if let old = swipe.old {
          swipe.to = wanted
          startSlide(old, incoming: true, direction: wanted > swipe.from ? 1 : -1)
          slideTarget = (swipe.from, wanted)
        }
      } else if let old = swipe.old {
        swipe.edge = true
        startSlide(old, incoming: false, direction: swipe.travel < 0 ? 1 : -1)
      }
    }
    self.swipe = swipe
    let width = max(bounds.width, 1)
    if swipe.edge {
      // Stretches less the further it goes, and never past the way it started.
      let along = max(0, -swipe.travel * slideView.direction)
      slideSpring.jump(to: along / (1 + along / (0.18 * width)) / width)
    } else if let to = swipe.to {
      slideSpring.jump(to: min(max(-swipe.travel * (to > swipe.from ? 1 : -1) / width, 0), 1))
    }
  }

  private func finishSwipe(cancelled: Bool, at time: TimeInterval) {
    guard let swipe else { return }
    self.swipe = nil
    let width = max(bounds.width, 1)
    let sign: CGFloat = swipe.edge ? slideView.direction : swipe.to.map { $0 > swipe.from ? 1 : -1 } ?? 1
    // Speed towards the target: fingers left (negative travel) move towards a Space on the right.
    let speed = time - (swipe.samples.last?.time ?? time) > 0.1 ? 0 : -swipeSpeed(swipe) * sign
    let progress = slideSpring.value
    var lands = false
    if let to = swipe.to, !swipe.edge, !cancelled {
      _ = to
      if speed <= -Self.swipeReverse {
        lands = false
      } else if speed >= Self.swipeFlick && abs(swipe.travel) >= 12 {
        lands = true
      } else {
        lands = progress > 0.5
      }
    }
    guard swipe.to != nil || swipe.edge else { return }
    let to = swipe.to
    slideDone = { [weak self] landed in
      guard let self, !swipe.edge, let to else { return }
      if landed {
        self.swipeCommits += 1
        self.swipeLanded = true
        self.delegate?.sidebar(self, selectSpace: to)
        self.swipeLanded = false
      } else {
        self.swipeCancels += 1
        if let space = self.spaces.indices.contains(swipe.from) ? self.spaces[swipe.from] : nil {
          self.shownSpace = space
          self.spaceHeader.show(space)
        }
        let saved = swipe.saved
        self.showLists(favorites: saved.favorites, pinned: saved.pinned, today: saved.today, active: saved.active)
        self.delegate?.sidebar(self, slideFrom: swipe.from, to: to, progress: 0)
      }
    }
    slideRunning = true
    // The spring goes on at the speed the fingers let go at.
    slideSpring.animate(to: lands ? 1 : 0, in: self, velocity: swipe.edge ? 0 : speed / width)
    if !slideSpring.isMoving { endSlide(landed: lands) }
  }

  /// For tests: a swipe of this many points (negative: fingers to the left), in steps a display frame apart, then let go.
  func debugSwipe(by distance: CGFloat, steps: Int, release: Bool) {
    var time = debugSwipeTime ?? ProcessInfo.processInfo.systemUptime
    if swipe == nil { beginSwipe() }
    let count = max(1, steps)
    for _ in 0..<count {
      time += 1.0 / 60
      updateSwipe(by: distance / CGFloat(count), at: time)
    }
    debugSwipeTime = time
    if release {
      debugSwipeTime = nil
      finishSwipe(cancelled: false, at: time)
    }
  }

  private var debugSwipeTime: TimeInterval?

  /// Move to ›'s Spaces: every other Space, for tabs and folders (favorites are every Space's).
  fileprivate func spaceChoices(_ item: (String, SidebarRowAction) -> NSMenuItem, for entries: [SidebarEntry]) -> [NSMenuItem] {
    guard spaces.count > 1, !entries.contains(where: { $0.kind == .favorite }) else { return [] }
    return spaces.enumerated().compactMap { index, space in
      guard index != spaceIndex else { return nil }
      let made = item(space.name, .moveToSpace(space.id))
      made.image = space.icon
      return made
    }
  }

  private func reuse<V: NSView>(_ views: [V], count: Int, in parent: NSView, make: () -> V) -> [V] {
    var views = views
    while views.count > count { views.removeLast().removeFromSuperview() }
    while views.count < count {
      let view = make()
      parent.addSubview(view)
      views.append(view)
    }
    return views
  }

}

final class WindowLights: NSView {
  static let width: CGFloat = 12 * 3 + 11 * 2
  private let buttons: [WindowLightButton] = [
    WindowLightButton(kind: .close), WindowLightButton(kind: .minimize), WindowLightButton(kind: .zoom),
  ]

  override init(frame: NSRect) {
    super.init(frame: frame)
    buttons.forEach(addSubview)
    addTrackingArea(NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }

  required init?(coder: NSCoder) { fatalError() }

  override var mouseDownCanMoveWindow: Bool { false }

  override func layout() {
    super.layout()
    for (index, button) in buttons.enumerated() {
      button.frame = NSRect(x: CGFloat(index) * 23 + 2, y: (bounds.height - 12) / 2, width: 12, height: 12)
    }
  }

  override func mouseEntered(with event: NSEvent) { buttons.forEach { $0.lit = true } }
  override func mouseExited(with event: NSEvent) { buttons.forEach { $0.lit = false } }
}

final class WindowLightButton: NSView {
  enum Kind { case close, minimize, zoom }

  let kind: Kind
  private let glyph = NSImageView()
  var lit = false {
    didSet { needsDisplay = true }
  }

  init(kind: Kind) {
    self.kind = kind
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 6
    let symbol: String
    switch kind {
    case .close: symbol = "xmark"
    case .minimize: symbol = "minus"
    case .zoom: symbol = "arrow.up.left.and.arrow.down.right"
    }
    glyph.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    glyph.symbolConfiguration = .init(pointSize: kind == .zoom ? 6 : 7, weight: .bold)
    glyph.contentTintColor = NSColor.black.withAlphaComponent(0.55)
    addSubview(glyph)
    setAccessibilityRole(.button)
    setAccessibilityLabel(kind == .close ? "Close" : kind == .minimize ? "Minimize" : "Full Screen")
  }

  required init?(coder: NSCoder) { fatalError() }

  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func layout() {
    super.layout()
    glyph.frame = bounds
  }

  override func updateLayer() {
    let colour: NSColor
    if lit {
      switch kind {
      case .close: colour = NSColor(srgbRed: 1, green: 0.373, blue: 0.341, alpha: 1)
      case .minimize: colour = NSColor(srgbRed: 0.996, green: 0.737, blue: 0.180, alpha: 1)
      case .zoom: colour = NSColor(srgbRed: 0.157, green: 0.784, blue: 0.251, alpha: 1)
      }
    } else {
      colour = SidebarColors.lightsIdle
    }
    layer?.backgroundColor = colour.cgColor
    glyph.isHidden = !lit
  }

  override func mouseUp(with event: NSEvent) {
    guard let window, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
    switch kind {
    case .close: window.performClose(nil)
    case .minimize: window.performMiniaturize(nil)
    case .zoom:
      if event.modifierFlags.contains(.option) { window.performZoom(nil) } else { window.toggleFullScreen(nil) }
    }
  }

  override func mouseDown(with event: NSEvent) {}

  override func accessibilityPerformPress() -> Bool {
    guard let window else { return false }
    switch kind {
    case .close: window.performClose(nil)
    case .minimize: window.performMiniaturize(nil)
    case .zoom: window.toggleFullScreen(nil)
    }
    return true
  }
}

/// An icon button of Ray's chrome (the sidebar, the page's toolbar, the find bar, downloads): a grey SF Symbol, a fill
/// under the pointer, and its name for VoiceOver and as its tooltip.
class HoverIconButton: NSButton {
  static func make(_ symbol: String, label: String, size: CGFloat, weight: NSFont.Weight = .medium,
                   history: Bool = false) -> HoverIconButton {
    let button = history ? HistoryButton() : HoverIconButton()
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    button.symbolConfiguration = .init(pointSize: size, weight: weight)
    button.isBordered = false
    button.bezelStyle = .regularSquare
    button.imagePosition = .imageOnly
    button.contentTintColor = .secondaryLabelColor
    button.refusesFirstResponder = true
    button.toolTip = label
    return button
  }

  private var hovered = false
  /// Keeps the hover fill while what the button opens is showing.
  var isHeld = false { didSet { needsDisplay = true } }
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.cornerRadius = 8
    layer?.cornerCurve = .continuous
    addTrackingArea(NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }

  required init?(coder: NSCoder) { fatalError() }

  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func updateLayer() {
    layer?.backgroundColor = ((hovered || isHeld) && isEnabled ? SidebarColors.fill : .clear).cgColor
  }

  override func mouseEntered(with event: NSEvent) {
    hovered = true
    needsDisplay = true
  }

  override func mouseExited(with event: NSEvent) {
    hovered = false
    needsDisplay = true
  }
}

/// Back and forward (page bar and sidebar): a right-click, ⌃-click, a press held 0.5 s (Chrome's
/// `toolbar_button.cc`) or a drag down past 5 pt opens their history list (`HistoryList.swift`) instead of going; a
/// quick click still goes. Its own class: overriding `mouseDown` changes how AppKit tracks every button's press.
final class HistoryButton: HoverIconButton {
  var onHistory: (() -> Void)?
  /// ⌘-click or a middle click: the page back (or forward) in a new tab, as Arc and Chrome do.
  var onNewTab: (() -> Void)?
  static let holdDelay: TimeInterval = 0.5
  /// How the last press on a history button ended, for the state log: click, hold, drag, right or control.
  static var lastPress = ""

  override func mouseDown(with event: NSEvent) {
    guard let onHistory, isEnabled, let window else { return super.mouseDown(with: event) }
    if event.modifierFlags.contains(.command), let onNewTab {
      Self.lastPress = "command"
      return onNewTab()
    }
    if event.modifierFlags.contains(.control) {
      Self.lastPress = "control"
      return onHistory()
    }
    isHighlighted = true
    let start = event.locationInWindow
    let deadline = Date().addingTimeInterval(Self.holdDelay)
    while true {
      guard let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: deadline,
                                        inMode: .eventTracking, dequeue: true) else {
        isHighlighted = false
        Self.lastPress = "hold"
        return onHistory()
      }
      if next.type == .leftMouseUp {
        isHighlighted = false
        Self.lastPress = "click"
        if bounds.contains(convert(next.locationInWindow, from: nil)) { sendAction(action, to: target) }
        return
      }
      // Window coordinates run up: a drag down lowers y.
      if start.y - next.locationInWindow.y > 5 {
        isHighlighted = false
        Self.lastPress = "drag"
        return onHistory()
      }
    }
  }

  override func rightMouseDown(with event: NSEvent) {
    guard let onHistory, isEnabled else { return super.rightMouseDown(with: event) }
    Self.lastPress = "right"
    onHistory()
  }

  override func otherMouseDown(with event: NSEvent) {
    guard event.buttonNumber == 2, middleClick() else { return super.otherMouseDown(with: event) }
  }

  @discardableResult
  private func middleClick() -> Bool {
    guard isEnabled, let onNewTab else { return false }
    Self.lastPress = "middle"
    onNewTab()
    return true
  }

  /// For tests: a press as the pointer would make it, at the button's middle: `click` (released at once), `hold`
  /// (never released), `drag` (moved down 20 pt), `right` or `control`.
  func simulatePress(_ how: String) -> Bool {
    guard let window else { return false }
    let point = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
    func event(_ type: NSEvent.EventType, _ at: NSPoint, _ flags: NSEvent.ModifierFlags = []) -> NSEvent? {
      NSEvent.mouseEvent(with: type, location: at, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    }
    switch how {
    case "click", "hold", "drag":
      if how == "click", let up = event(.leftMouseUp, point) { NSApp.postEvent(up, atStart: false) }
      if how == "drag", let drag = event(.leftMouseDragged, NSPoint(x: point.x, y: point.y - 20)) { NSApp.postEvent(drag, atStart: false) }
      guard let down = event(.leftMouseDown, point) else { return false }
      mouseDown(with: down)
    case "right":
      guard let down = event(.rightMouseDown, point) else { return false }
      rightMouseDown(with: down)
    case "control":
      guard let down = event(.leftMouseDown, point, .control) else { return false }
      mouseDown(with: down)
    case "command":
      guard let down = event(.leftMouseDown, point, .command) else { return false }
      mouseDown(with: down)
    case "middle":
      return middleClick()
    default:
      return false
    }
    return true
  }
}

private final class SelectionChoice {
  let action: SidebarRowAction
  let entries: [SidebarEntry]
  init(action: SidebarRowAction, entries: [SidebarEntry]) {
    self.action = action
    self.entries = entries
  }
}

private final class RowMenuChoice {
  let action: SidebarRowAction
  let entry: SidebarEntry

  init(action: SidebarRowAction, entry: SidebarEntry) {
    self.action = action
    self.entry = entry
  }
}

final class AddressPill: NSView {
  var onClick: (() -> Void)?
  private let label = NSTextField(labelWithString: "")
  private let securityIcon = NSImageView()
  private let searchIcon = NSImageView()
  /// Site controls (extensions, permissions, the site's actions) at the end of the address field, as Dia's address
  /// bar has them; shown while there's a page.
  let siteButton = HoverIconButton.make("slider.horizontal.3", label: "Site Controls", size: 13)
  var onSiteControls: (() -> Void)?
  private(set) var text = ""
  private(set) var look = ConnectionLook.quiet

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.cornerCurve = .continuous
    label.font = .systemFont(ofSize: 13)
    label.textColor = .secondaryLabelColor
    label.lineBreakMode = .byTruncatingHead
    securityIcon.symbolConfiguration = .init(pointSize: 12, weight: .medium)
    searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
    searchIcon.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
    searchIcon.contentTintColor = .tertiaryLabelColor
    siteButton.isHidden = true
    siteButton.target = self
    siteButton.action = #selector(showSiteControls)
    addSubview(siteButton)
    addSubview(searchIcon)
    addSubview(securityIcon)
    addSubview(label)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func updateLayer() {
    layer?.backgroundColor = SidebarColors.fill.cgColor
  }

  override func mouseDown(with event: NSEvent) { onClick?() }

  @objc private func showSiteControls() { onSiteControls?() }

  private var empty = true
  var showsSiteButton = true {
    didSet {
      guard oldValue != showsSiteButton else { return }
      siteButton.isHidden = empty || !showsSiteButton
      needsLayout = true
    }
  }

  var debug: [String: Any] {
    layoutSubtreeIfNeeded()
    return ["look": "\(look)", "icon": !securityIcon.isHidden, "textOffset": label.frame.midY - bounds.midY]
  }

  func show(url: String, security: String?) {
    // A view-source: address's host is its inner URL's: a long one loses its start there too.
    let components = URLComponents(string: AddressInput.innerURL(of: url))
    let hasHost = !(components?.host ?? "").isEmpty
    text = AddressInput.pillText(for: url)
    let empty = text.isEmpty
    label.stringValue = empty ? "Search or Enter URL…" : text
    label.lineBreakMode = hasHost ? .byTruncatingHead : .byTruncatingTail
    label.textColor = empty ? .tertiaryLabelColor : .secondaryLabelColor
    searchIcon.isHidden = !empty
    self.empty = empty
    siteButton.isHidden = empty || !showsSiteButton
    let look = ConnectionLook.of(level: security, url: url)
    securityIcon.image = look.symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: look.label) }
    securityIcon.contentTintColor = look.tint
    securityIcon.isHidden = empty || look.symbol == nil
    self.look = look
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let mid = bounds.height / 2
    securityIcon.frame = NSRect(x: 12, y: mid - 8, width: 16, height: 16)
    searchIcon.frame = securityIcon.frame
    let x: CGFloat = securityIcon.isHidden && searchIcon.isHidden ? 12 : 34
    siteButton.frame = NSRect(x: bounds.width - 32, y: mid - 13, width: 26, height: 26)
    let right: CGFloat = siteButton.isHidden ? 12 : 36
    // The label draws from its frame's top, so a frame of exactly one line keeps the text on the field's middle.
    let line = ceil(label.intrinsicContentSize.height)
    label.frame = NSRect(x: x, y: (mid - line / 2).rounded(), width: bounds.width - x - right, height: line)
  }
}

final class FavoriteTileView: NSView, Liftable {
  // Moved to a display of another scale: the icon goes back on its pixels.
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    needsLayout = true
  }
  var onClick: (() -> Void)?
  var onPointer: ((NSEvent) -> Void)?
  /// Its context menu, made at the right-click.
  var menuProvider: (() -> NSMenu?)?
  private let icon = NSImageView()
  var iconView: NSView { icon }
  var iconFaded: Bool { icon.alphaValue < 1 }
  private var selected = false
  private var lifted = false
  private(set) var hovered = false
  /// The hover brightening: a layer over the tile's fill whose opacity fades (0.12 s) with the pointer.
  private let hoverFill = CALayer()
  static let hoverFade: CFTimeInterval = 0.12
  /// Fades begun, for tests (a fade is too short to catch mid-way).
  static var fadesStarted = 0
  /// Selected, Arc's ring and wash from the tile's own favicon (none for the globe).
  private let selection = TileSelectionLayer()
  private var favicon: NSImage?
  var ringShown: Bool { !selection.isHidden }
  /// Ardia's sound mark on a favorite: an 8 pt filled speaker in the tile's bottom right (3 pt up, 4 pt in). The row
  /// menu mutes; the mark takes no click.
  private let soundBadge = NSImageView()
  private(set) var soundShown: SidebarView.Sound?
  /// The share mark on a favorite: an 8 pt filled screen (shared, in the profile's colour) or a red dot (sharing) in
  /// the tile's bottom left. The row menu has nothing for it; it takes no click.
  private let shareBadge = NSImageView()
  private(set) var shareShown: ShareMark?

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.cornerCurve = .continuous
    layer?.addSublayer(selection)
    hoverFill.cornerRadius = 10
    hoverFill.cornerCurve = .continuous
    hoverFill.opacity = 0
    layer?.addSublayer(hoverFill)
    icon.imageScaling = .scaleProportionallyUpOrDown
    addSubview(icon)
    soundBadge.symbolConfiguration = .init(pointSize: 8, weight: .regular)
    soundBadge.contentTintColor = .secondaryLabelColor
    soundBadge.isHidden = true
    addSubview(soundBadge)
    shareBadge.symbolConfiguration = .init(pointSize: 8, weight: .regular)
    shareBadge.isHidden = true
    addSubview(shareBadge)
    addTrackingArea(NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }

  required init?(coder: NSCoder) { fatalError() }

  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func updateLayer() {
    let ringed = updateSelection()
    layer?.backgroundColor = ringed ? NSColor.clear.cgColor
      : (lifted ? SidebarColors.lifted : selected ? SidebarColors.selected : SidebarColors.fill).cgColor
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    hoverFill.backgroundColor = SidebarColors.tileHover.cgColor
    CATransaction.commit()
    Lift.shadow(layer, lifted, radius: 10)
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    hoverFill.frame = bounds
    selection.frame = bounds
    CATransaction.commit()
    updateSelection()
    // Arc's 16 pt favicon.
    icon.frame = PixelGrid.align(NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16), in: self)
    soundBadge.frame = NSRect(x: bounds.width - 4 - 12, y: 3, width: 12, height: 10)
    shareBadge.frame = NSRect(x: 4, y: 3, width: 12, height: 10)
    residency.placeDot(at: CGPoint(x: bounds.midX, y: 6))
  }

  /// Shows or hides the selected face; true when it shows.
  @discardableResult private func updateSelection() -> Bool {
    let blurred = selected && !lifted ? favicon.flatMap(BlurredIcon.of) : nil
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    selection.show(blurred, dark: dark, radius: 10, scale: window?.backingScaleFactor ?? 2)
    return blurred != nil
  }

  /// Whether the brightening is (fading) in: only for a tile that is neither selected nor being dragged.
  var hoverShown: Bool { hoverFill.opacity > 0.5 }

  func setHovered(_ on: Bool) {
    hovered = on
    updateHover()
  }

  private func updateHover() {
    let target: Float = hovered && !selected && !lifted ? 1 : 0
    guard hoverFill.opacity != target else { return }
    let from = hoverFill.presentation()?.opacity ?? hoverFill.opacity
    hoverFill.opacity = target
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = from
    fade.toValue = target
    fade.duration = Self.hoverFade
    fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
    hoverFill.add(fade, forKey: "hover")
    Self.fadesStarted += 1
  }

  override func mouseEntered(with event: NSEvent) { setHovered(isTopmost(at: event)) }
  override func mouseExited(with event: NSEvent) { setHovered(false) }

  func setLifted(_ lifted: Bool) {
    self.lifted = lifted
    needsDisplay = true
    updateHover()
  }

  // The icon would take the press and keep the drag for itself.
  override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseDown(with event: NSEvent) {
    onPointer?(event)
    onClick?()
  }

  override func mouseDragged(with event: NSEvent) { onPointer?(event) }
  override func mouseUp(with event: NSEvent) { onPointer?(event) }
  override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() ?? super.menu(for: event) }

  let residency = TabResidency()

  func show(_ entry: SidebarEntry, icon image: NSImage?, selected: Bool) {
    self.selected = selected
    favicon = image
    icon.setImage(image ?? RowSymbols.named("globe"))
    icon.contentTintColor = image == nil ? .secondaryLabelColor : nil
    icon.alphaValue = SidebarView.iconAlpha(for: entry)
    residency.show(entry, in: self)
    let sound = SidebarView.sound(for: entry)
    if sound != soundShown {
      soundShown = sound
      soundBadge.isHidden = sound == nil
      soundBadge.image = sound.flatMap {
        NSImage(systemSymbolName: $0 == .muted ? "speaker.slash.fill" : "speaker.wave.2.fill", accessibilityDescription: nil)
      }
    }
    let share = SidebarView.share(for: entry)
    if share != shareShown {
      shareShown = share
      shareBadge.isHidden = share == nil
      shareBadge.image = share.flatMap {
        NSImage(systemSymbolName: $0 == .shared ? "rectangle.inset.filled" : "circle.fill", accessibilityDescription: nil)
      }
      shareBadge.contentTintColor = share == .shared ? ProfileColor.accent : .systemRed
    }
    toolTip = entry.displayTitle
    needsDisplay = true
    updateHover()
  }
}

/// The symbols rows and tiles show again on every refresh of the sidebar (each tab switch is one): one image per
/// symbol, and an image view takes an image only when it isn't the one it has. A new `NSImage` each time made
/// AppKit draw every row's symbols again on every switch (3–4 ms of the main thread with 8 tabs).
enum RowSymbols {
  private static var images: [String: NSImage] = [:]
  /// For the state log: images handed to rows' and tiles' image views since launch (`sidebar.iconSets`).
  static var sets = 0

  static func named(_ symbol: String, label: String? = nil) -> NSImage? {
    let key = label.map { "\(symbol)|\($0)" } ?? symbol
    if let image = images[key] { return image }
    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    images[key] = image
    return image
  }
}

extension NSImageView {
  /// Sets the image unless it's the one shown.
  func setImage(_ new: NSImage?) {
    guard image !== new else { return }
    RowSymbols.sets += 1
    image = new
  }
}

final class SidebarRowView: NSView, Liftable, NSTextFieldDelegate {
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    needsLayout = true
  }
  enum Part { case icon, body }

  let residency = TabResidency()

  var onClick: ((Part) -> Void)?
  /// A double click on the title (not the icon); nil for rows that don't take one.
  var onDoubleClick: (() -> Void)?
  var onPointer: ((NSEvent) -> Void)?
  /// Its context menu, made at the right-click.
  var menuProvider: (() -> NSMenu?)?
  private var lifted = false
  private let chevron = NSImageView()
  private(set) var isFolderRow = false
  private var editor: NSTextField?
  /// A folder row hidden-in-waiting: fading out into its folder, ignoring the pointer, until its fade ends.
  var collapsing = false
  /// Lets a stale fade-out completion know it was overtaken.
  var foldToken = 0
  /// Set while the sidebar shows a refresh that toggled a folder, so the chevron turns instead of jumping.
  var animatesFold = false
  private var shownFolder: UUID?
  private var chevronOpen: Bool?
  /// The "Done" button at the end of the field while renaming.
  private let doneButton = PointingButton()
  private var onRenamed: ((String?) -> Void)?
  /// Lit while a dragged tab would drop into this folder.
  var dropTarget = false {
    didSet {
      guard oldValue != dropTarget else { return }
      needsDisplay = true
      updateFolderIcon(animated: true)
    }
  }
  /// A folder's own icon (layers, its flap opens), in place of `icon` on folder rows.
  let folderIcon = FolderIconView()
  /// How many tabs a folder row's folder holds (set by the sidebar before `show`): a closed one shows it.
  var folderCount = 0
  private let countLabel = NSTextField(labelWithString: "")
  private var showsCount = false
  private var folderIsOpen = true
  var onClose: (() -> Void)?
  /// The sound mark's click: mute or unmute the tab.
  var onSound: (() -> Void)?
  private let icon = NSImageView()
  var iconFaded: Bool { icon.alphaValue < 1 }
  /// Ardia's: right after the favicon, an 18 × 16 pt button with a 12 pt speaker, shown while the tab plays or is
  /// muted (owner's pick, `docs/mocks/tab-details.html`), never hidden by the hover's close button.
  private let soundButton = NSButton()
  private(set) var soundShown: SidebarView.Sound?
  /// The share mark, in the sound mark's slot (the sound mark moves after it): the shared tab's filled screen in the
  /// profile's colour, the sharing tab's red dot (owner's pick A, `docs/mocks/screen-share.html`). Its click stops
  /// the share.
  var onShare: (() -> Void)?
  private let shareButton = NSButton()
  private(set) var shareShown: ShareMark?
  private let slash = NSTextField(labelWithString: "/")
  private let title = NSTextField(labelWithString: "")
  private let subtitle = NSTextField(labelWithString: "")
  private let closeButton = NSButton()
  private var selected = false
  private var hovered = false
  private var isNewTab = false
  private var away = false
  private var closable = false
  private let fill = CALayer()
  static let fillInset: CGFloat = 3
  /// Arc's row corners (Ardia's `radius.card`).
  static let fillRadius: CGFloat = 10

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    fill.cornerRadius = Self.fillRadius
    fill.cornerCurve = .continuous
    layer?.addSublayer(fill)
    icon.imageScaling = .scaleProportionallyUpOrDown
    slash.font = .systemFont(ofSize: 16, weight: .light)
    slash.textColor = .tertiaryLabelColor
    // Measured against Arc (2026-10-27): titles 14 pt regular, the host under them 11 pt.
    title.font = .systemFont(ofSize: 14)
    title.lineBreakMode = .byTruncatingTail
    subtitle.font = .systemFont(ofSize: 11)
    subtitle.textColor = .secondaryLabelColor
    subtitle.lineBreakMode = .byTruncatingTail
    closeButton.isBordered = false
    closeButton.imagePosition = .imageOnly
    closeButton.symbolConfiguration = .init(pointSize: 11, weight: .bold)
    closeButton.contentTintColor = .secondaryLabelColor
    closeButton.target = self
    closeButton.action = #selector(close)
    closeButton.refusesFirstResponder = true
    soundButton.isBordered = false
    soundButton.imagePosition = .imageOnly
    soundButton.symbolConfiguration = .init(pointSize: 12, weight: .regular)
    soundButton.contentTintColor = .secondaryLabelColor
    soundButton.target = self
    soundButton.action = #selector(toggleSound)
    soundButton.refusesFirstResponder = true
    soundButton.isHidden = true
    soundButton.wantsLayer = true
    shareButton.isBordered = false
    shareButton.imagePosition = .imageOnly
    shareButton.target = self
    shareButton.action = #selector(stopSharing)
    shareButton.refusesFirstResponder = true
    shareButton.isHidden = true
    shareButton.wantsLayer = true
    chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
    chevron.symbolConfiguration = .init(pointSize: 9, weight: .semibold)
    chevron.contentTintColor = .tertiaryLabelColor
    chevron.isHidden = true
    chevron.wantsLayer = true
    doneButton.title = "Done"
    doneButton.font = .systemFont(ofSize: 11, weight: .medium)
    doneButton.isBordered = false
    doneButton.bezelStyle = .inline
    doneButton.wantsLayer = true
    doneButton.layer?.cornerRadius = 6
    doneButton.layer?.cornerCurve = .continuous
    doneButton.layer?.backgroundColor = SidebarColors.fill.cgColor
    doneButton.contentTintColor = .labelColor
    doneButton.target = self
    doneButton.action = #selector(pressDone)
    doneButton.refusesFirstResponder = true
    countLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    countLabel.textColor = .secondaryLabelColor
    countLabel.alignment = .right
    countLabel.isHidden = true
    folderIcon.isHidden = true
    [icon, folderIcon, soundButton, shareButton, slash, title, subtitle, closeButton, chevron, countLabel].forEach(addSubview)
    addTrackingArea(NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func updateLayer() {
    let color: NSColor = dropTarget ? ProfileColor.accent.withAlphaComponent(0.22)
      : lifted ? SidebarColors.lifted : selected ? SidebarColors.selected : hovered ? SidebarColors.hover : .clear
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    fill.backgroundColor = color.cgColor
    fill.borderWidth = dropTarget ? 1 : 0
    doneButton.layer?.backgroundColor = SidebarColors.fill.cgColor
    fill.borderColor = ProfileColor.accent.withAlphaComponent(0.65).cgColor
    Lift.shadow(fill, lifted, radius: Self.fillRadius)
    CATransaction.commit()
  }

  func setLifted(_ lifted: Bool) {
    self.lifted = lifted
    needsDisplay = true
  }

  // Only the close button handles its own clicks; the icon and labels would keep a drag for themselves.
  override func hitTest(_ point: NSPoint) -> NSView? {
    if collapsing { return nil }
    guard let hit = super.hitTest(point) else { return nil }
    if let editor, hit === editor || hit.isDescendant(of: editor) { return hit }
    if hit === doneButton || hit === soundButton || hit === shareButton { return hit }
    return hit === closeButton || hit.isDescendant(of: closeButton) ? hit : self
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseEntered(with event: NSEvent) { setHovered(isTopmost(at: event)) }
  override func mouseExited(with event: NSEvent) { setHovered(false) }

  /// The pointer over the row (tests hover through here too).
  func setHovered(_ on: Bool) {
    guard hovered != on else { return }
    hovered = on
    updateClose()
    updateFolderIcon(animated: true)
    needsDisplay = true
  }

  /// For tests: the title the row shows.
  var debugTitle: String { title.stringValue }

  private func updateFolderIcon(animated: Bool) {
    guard isFolderRow else { return }
    folderIcon.setState(open: folderIsOpen, hovered: hovered, dropTarget: dropTarget, animated: animated)
  }

  override func mouseDown(with event: NSEvent) {
    onPointer?(event)
    let point = convert(event.locationInWindow, from: nil)
    let part: Part = point.x < title.frame.minX - 2 ? .icon : .body
    if event.clickCount == 2, part == .body, editor == nil, let onDoubleClick {
      onDoubleClick()
      return
    }
    onClick?(part)
  }

  override func mouseDragged(with event: NSEvent) { onPointer?(event) }
  override func mouseUp(with event: NSEvent) { onPointer?(event) }

  override func otherMouseDown(with event: NSEvent) {
    if event.buttonNumber == 2, closable { onClose?() }
  }

  override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() ?? super.menu(for: event) }

  /// The folder's icon or the tab's: where Change Icon's panel points.
  var iconView: NSView { isFolderRow ? folderIcon : icon }

  @objc private func close() { onClose?() }
  @objc private func toggleSound() { onSound?() }
  @objc private func stopSharing() { onShare?() }

  /// For tests: the share mark's own click.
  func pressShare() -> Bool {
    guard shareShown != nil, !shareButton.isHidden else { return false }
    shareButton.performClick(nil)
    return true
  }

  private func showShare(_ share: ShareMark?) {
    // The profile's colour may have changed since.
    if let share { shareButton.contentTintColor = share == .shared ? ProfileColor.accent : .systemRed }
    guard share != shareShown else { return }
    let appearing = shareShown == nil
    shareShown = share
    shareButton.isHidden = share == nil
    needsLayout = true
    guard let share else { return }
    let shared = share == .shared
    shareButton.image = NSImage(systemSymbolName: shared ? "rectangle.inset.filled" : "circle.fill",
                                accessibilityDescription: "Stop Sharing")
    shareButton.symbolConfiguration = .init(pointSize: shared ? 12 : 7, weight: .regular)
    shareButton.contentTintColor = shared ? ProfileColor.accent : .systemRed
    shareButton.toolTip = "Stop Sharing"
    if appearing, window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = 1
      fade.duration = 0.2
      fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
      shareButton.layer?.add(fade, forKey: "appear")
    }
  }

  /// For tests: the sound mark's own click.
  func pressSound() -> Bool {
    guard soundShown != nil, !soundButton.isHidden else { return false }
    soundButton.performClick(nil)
    return true
  }

  private func showSound(_ sound: SidebarView.Sound?) {
    guard sound != soundShown else { return }
    let appearing = soundShown == nil
    soundShown = sound
    soundButton.isHidden = sound == nil
    needsLayout = true
    guard let sound else { return }
    let muted = sound == .muted
    soundButton.image = NSImage(systemSymbolName: muted ? "speaker.slash" : "speaker.wave.2",
                                accessibilityDescription: muted ? "Unmute Tab" : "Mute Tab")
    soundButton.toolTip = muted ? "Unmute Tab" : "Mute Tab"
    // Chrome's alert indicator fades in over 200 ms.
    if appearing, window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = 1
      fade.duration = 0.2
      fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
      soundButton.layer?.add(fade, forKey: "appear")
    }
  }

  func setSelected(_ selected: Bool) {
    guard self.selected != selected else { return }
    self.selected = selected
    needsDisplay = true
  }

  func showNewTab() {
    isNewTab = true
    icon.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
    icon.symbolConfiguration = .init(pointSize: 14, weight: .medium)
    icon.contentTintColor = .secondaryLabelColor
    title.stringValue = "New Tab"
    title.textColor = .secondaryLabelColor
    title.font = .systemFont(ofSize: 14)
    subtitle.isHidden = true
    slash.isHidden = true
    closeButton.isHidden = true
    showSound(nil)
    showShare(nil)
  }

  func show(_ entry: SidebarEntry, icon image: NSImage?, selected: Bool) {
    if entry.isFolder {
      showFolder(entry)
      return
    }
    isFolderRow = false
    chevron.isHidden = true
    countLabel.isHidden = true
    folderIcon.isHidden = true
    icon.isHidden = false
    self.selected = selected
    away = entry.isAwayFromPinned && entry.isLive
    closable = entry.kind == .today || entry.isLive
    icon.setImage(image ?? RowSymbols.named("globe"))
    icon.contentTintColor = image == nil ? .secondaryLabelColor : nil
    icon.alphaValue = SidebarView.iconAlpha(for: entry)
    residency.show(entry, in: self)
    showSound(SidebarView.sound(for: entry))
    showShare(SidebarView.share(for: entry))
    slash.isHidden = !away
    title.stringValue = entry.displayTitle
    title.textColor = .labelColor
    subtitle.stringValue = entry.host
    // Arc shows a closed tab by its title alone; the host only tells you a pinned tab has wandered off its page.
    let showsHost = entry.isLive && entry.isAwayFromPinned
    subtitle.isHidden = !showsHost || entry.host.isEmpty || entry.host == entry.displayTitle
    let close = RowSymbols.named(entry.kind == .today ? "xmark" : "minus", label: "Close")
    if closeButton.image !== close { closeButton.image = close }
    toolTip = away ? "Click the icon to go back to the pinned page" : nil
    updateClose()
    needsLayout = true
    needsDisplay = true
  }

  /// A pinned folder: folder icon, its name, and a chevron that points down while it's open.
  private func showFolder(_ entry: SidebarEntry) {
    isFolderRow = true
    selected = false
    away = false
    closable = false
    let open = entry.isOpen ?? true
    let turns = animatesFold && shownFolder == entry.id && chevronOpen != nil && chevronOpen != open
    icon.isHidden = true
    showSound(nil)
    showShare(nil)
    folderIcon.isHidden = false
    folderIcon.show(color: entry.color, icon: entry.icon)
    folderIsOpen = open
    folderIcon.setState(open: open, hovered: hovered, dropTarget: dropTarget, animated: turns)
    residency.show(entry, in: self)
    slash.isHidden = true
    // An unnamed folder (a tab group an extension didn't name) goes by its tabs, in grey.
    title.stringValue = entry.title.isEmpty ? (folderCount == 1 ? "1 tab" : "\(folderCount) tabs") : entry.title
    title.textColor = entry.title.isEmpty ? .secondaryLabelColor : .labelColor
    countLabel.stringValue = String(folderCount)
    showsCount = !open && folderCount > 0 && !entry.title.isEmpty
    updateCount()
    subtitle.isHidden = true
    chevron.isHidden = editor != nil
    setChevron(open: open, animated: turns)
    shownFolder = entry.id
    chevronOpen = open
    toolTip = nil
    updateClose()
    needsLayout = true
    needsDisplay = true
  }

  /// The chevron always points right and turns a quarter (clockwise, to point down) as the folder opens.
  private func setChevron(open: Bool, animated: Bool) {
    guard let layer = chevron.layer else { return }
    chevron.setImage(RowSymbols.named("chevron.right"))
    // AppKit's backing layers turn about their anchor point, which isn't always the middle: turn about the middle.
    let angle: CGFloat = open ? -.pi / 2 : 0
    let d = CGPoint(x: (layer.anchorPoint.x - 0.5) * layer.bounds.width, y: (layer.anchorPoint.y - 0.5) * layer.bounds.height)
    let turned = CGPoint(x: cos(angle) * d.x - sin(angle) * d.y, y: sin(angle) * d.x + cos(angle) * d.y)
    let transform = CGAffineTransform(a: cos(angle), b: sin(angle), c: -sin(angle), d: cos(angle),
                                      tx: turned.x - d.x, ty: turned.y - d.y)
    let from = layer.presentation()?.transform ?? layer.transform
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.setAffineTransform(transform)
    CATransaction.commit()
    guard animated else {
      layer.removeAnimation(forKey: "fold.chevron")
      return
    }
    let turn = CABasicAnimation(keyPath: "transform")
    turn.fromValue = NSValue(caTransform3D: from)
    turn.toValue = NSValue(caTransform3D: layer.transform)
    turn.duration = 0.2
    turn.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
    layer.add(turn, forKey: "fold.chevron")
  }

  /// For tests: where the chevron's tip and middle are in the row, as "tipDx,tipDy,midX,midY" with y down.
  var chevronTip: String {
    guard let own = chevron.layer, let rowLayer = layer else { return "" }
    let middle = own.convert(CGPoint(x: own.bounds.midX, y: own.bounds.midY), to: rowLayer)
    let tip = own.convert(CGPoint(x: own.bounds.maxX, y: own.bounds.midY), to: rowLayer)
    let down: CGFloat = rowLayer.isGeometryFlipped ? 1 : -1
    let middleY = rowLayer.isGeometryFlipped ? middle.y : rowLayer.bounds.height - middle.y
    return String(format: "%.1f,%.1f,%.1f,%.1f", tip.x - middle.x, down * (tip.y - middle.y), middle.x, middleY)
  }

  /// Fades the row to `alpha` from where it is drawn now (the layer's presentation while a fade runs).
  func fade(to alpha: CGFloat, from start: Float? = nil, delay: CFTimeInterval = 0, duration: CFTimeInterval = 0.16) {
    guard let layer else { return }
    let from = start ?? (layer.animation(forKey: "fold.opacity") != nil ? layer.presentation()?.opacity : nil) ?? layer.opacity
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    alphaValue = alpha
    CATransaction.commit()
    guard from != Float(alpha) else { return }
    let animation = CABasicAnimation(keyPath: "opacity")
    animation.fromValue = from
    animation.toValue = Float(alpha)
    animation.duration = duration
    animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
    if delay > 0 {
      animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
      animation.fillMode = .backwards
    }
    layer.add(animation, forKey: "fold.opacity")
  }

  /// Edits the title (or `text`: Edit Pinned Page's address) in place: Return keeps it, Escape keeps the old one.
  func beginRename(text: String? = nil, _ done: @escaping (String?) -> Void) {
    editor?.removeFromSuperview()
    let field = NSTextField(string: text ?? title.stringValue)
    field.font = title.font
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.delegate = self
    // The label's own frame puts the field's text exactly where the label drew it (an inset moves it).
    field.frame = title.frame
    addSubview(field)
    editor = field
    onRenamed = done
    title.isHidden = true
    chevron.isHidden = true
    updateClose()
    updateCount()
    addSubview(doneButton)
    needsLayout = true
    layoutSubtreeIfNeeded()
    window?.makeFirstResponder(field)
    field.currentEditor()?.selectAll(nil)
  }

  var isRenaming: Bool { editor != nil }

  /// The Done button's frame in window coordinates (top-left origin is the caller's job), nil when not renaming.
  var doneButtonFrame: NSRect? { editor == nil ? nil : doneButton.convert(doneButton.bounds, to: nil) }

  /// For tests: "close,dx,dy" while renaming: whether the close button or a folder's count shows, and the field's
  /// offset from the label.
  var renameLook: String? {
    guard let editor else { return nil }
    return String(format: "%d,%.1f,%.1f", closeButton.isHidden && countLabel.isHidden ? 0 : 1, editor.frame.minX - title.frame.minX,
                  editor.frame.minY - title.frame.minY)
  }

  /// What a click on Done does: keeps the typed name. For tests too.
  @objc func pressDone() {
    guard editor != nil else { return }
    endRename(editor?.stringValue)
  }

  func cancelRename() { endRename(nil) }

  private func endRename(_ name: String?) {
    guard let editor else { return }
    self.editor = nil
    editor.removeFromSuperview()
    doneButton.removeFromSuperview()
    title.isHidden = false
    chevron.isHidden = !isFolderRow
    updateClose()
    updateCount()
    needsLayout = true
    let done = onRenamed
    onRenamed = nil
    done?(name)
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    if selector == #selector(NSResponder.cancelOperation(_:)) {
      endRename(nil)
      return true
    }
    if selector == #selector(NSResponder.insertNewline(_:)) {
      endRename(editor?.stringValue)
      return true
    }
    return false
  }

  func controlTextDidEndEditing(_ notification: Notification) {
    endRename(editor?.stringValue)
  }

  private func updateClose() {
    let hidden = isNewTab || !closable || !(hovered || selected) || editor != nil
    guard closeButton.isHidden != hidden else { return }
    closeButton.isHidden = hidden
    // The title makes room for the button, and takes it back: on hover it ran under the button.
    needsLayout = true
  }

  /// For tests: the close button shows over the title's end.
  var closeOverlapsTitle: Bool { !closeButton.isHidden && title.frame.maxX > closeButton.frame.minX }

  /// A closed folder's tab count, hidden under the rename field's Done button (it showed through).
  private func updateCount() {
    countLabel.isHidden = !isFolderRow || !showsCount || editor != nil
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    fill.frame = bounds.insetBy(dx: 0, dy: Self.fillInset)
    CATransaction.commit()
    let mid = bounds.height / 2
    let iconSize: CGFloat = isNewTab ? 14 : 16
    icon.frame = PixelGrid.align(NSRect(x: 17 - iconSize / 2, y: mid - iconSize / 2, width: iconSize, height: iconSize), in: self)
    // To the half point: rows are 41 pt, so a whole-point frame put the icon 0.5 pt off their middle.
    folderIcon.frame = PixelGrid.align(NSRect(x: 7, y: ((mid - 9) * 2).rounded() / 2, width: 20, height: 18), in: self)
    residency.placeDot(at: CGPoint(x: 3.5, y: mid))
    // The share and sound marks between the favicon and the title (or the pinned tab's slash), which move over for
    // them.
    let shareShift: CGFloat = shareShown == nil ? 0 : 18
    let soundShift: CGFloat = shareShift + (soundShown == nil ? 0 : 18)
    shareButton.frame = NSRect(x: 29, y: mid - 8, width: 18, height: 16)
    soundButton.frame = NSRect(x: 29 + shareShift, y: mid - 8, width: 18, height: 16)
    slash.frame = NSRect(x: 28 + soundShift, y: mid - 11, width: 10, height: 22)
    let textX: CGFloat = (away ? 41 : 35) + soundShift
    closeButton.frame = NSRect(x: bounds.width - 30, y: mid - 11, width: 22, height: 22)
    chevron.frame = NSRect(x: bounds.width - 26, y: mid - 7, width: 14, height: 14)
    let doneWidth: CGFloat = 44
    doneButton.frame = NSRect(x: bounds.width - doneWidth - 8, y: mid - 10, width: doneWidth, height: 20)
    // A label's own size leaves its last glyph a hair short: room for it.
    let countWidth: CGFloat = countLabel.isHidden ? 0 : ceil(countLabel.intrinsicContentSize.width) + 4
    let countHeight = ceil(countLabel.intrinsicContentSize.height)
    countLabel.frame = NSRect(x: chevron.frame.minX - 2 - countWidth, y: (mid - countHeight / 2).rounded(), width: countWidth, height: countHeight)
    let trailing = editor != nil ? doneButton.frame.minX - 4
      : isFolderRow ? chevron.frame.minX - 4 - (countWidth > 0 ? countWidth + 4 : 0)
      : closeButton.isHidden ? bounds.width - 10 : closeButton.frame.minX - 4
    let textWidth = trailing - textX
    if subtitle.isHidden {
      title.frame = NSRect(x: textX, y: mid - 8.5, width: textWidth, height: 20)
    } else {
      title.frame = NSRect(x: textX, y: mid - 15, width: textWidth, height: 18)
      subtitle.frame = NSRect(x: textX, y: mid + 1.5, width: textWidth, height: 14)
    }
    editor?.frame = title.frame
  }
}

private enum Lift {
  static func shadow(_ layer: CALayer?, _ on: Bool, radius: CGFloat) {
    guard let layer else { return }
    layer.shadowOpacity = on ? 0.3 : 0
    layer.shadowRadius = 10
    layer.shadowOffset = CGSize(width: 0, height: -3)
    layer.shadowColor = NSColor.black.cgColor
    layer.shadowPath = on ? CGPath(roundedRect: layer.bounds, cornerWidth: radius, cornerHeight: radius, transform: nil) : nil
  }
}

/// Where a drag would land in favorites, lit Arc's way (accent tint and border): all of them, or the one tile that
/// opens when there are none.
/// Icons on whole device pixels: a 16 pt favicon at a half point (a 41 pt row's middle) is a whole pixel on a Retina
/// display but straddles two on a 1x monitor, where it drew smeared.
enum PixelGrid {
  /// Tests (`pixelscale`): lay out as on a display of this scale.
  static var scaleOverride: CGFloat?

  static func scale(of view: NSView) -> CGFloat {
    if let scale = scaleOverride { return scale }
    return view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
  }

  /// `rect` (in `view`) moved by under a pixel so its corner sits on the window's pixel grid; its size is kept.
  static func align(_ rect: NSRect, in view: NSView) -> NSRect {
    let scale = scale(of: view)
    let corner = view.convert(rect.origin, to: nil)
    let snapped = NSPoint(x: (corner.x * scale).rounded() / scale, y: (corner.y * scale).rounded() / scale)
    // Back through the view so a flipped one moves the right way.
    let origin = view.convert(snapped, from: nil)
    return NSRect(origin: origin, size: rect.size)
  }

  /// For tests: how far `view`'s frame sits off the pixel grid, in pixels.
  static func offGrid(_ view: NSView) -> CGFloat {
    let scale = scale(of: view)
    let frame = view.convert(view.bounds, to: nil)
    return max(abs(frame.minX * scale - (frame.minX * scale).rounded()), abs(frame.minY * scale - (frame.minY * scale).rounded()))
  }
}

final class DropHintView: NSView {
  private let outline = CAShapeLayer()
  private let label: NSTextField
  private let icon = NSImageView()
  private let inset: CGFloat
  /// Lit while the dragged tab would land here; dim while it's only on offer.
  var active = true {
    didSet { if oldValue != active { needsDisplay = true } }
  }

  init(symbol: String?, title: String, inset: CGFloat = SidebarRowView.fillInset) {
    label = NSTextField(labelWithString: title)
    self.inset = inset
    super.init(frame: .zero)
    wantsLayer = true
    outline.lineWidth = 1
    layer?.addSublayer(outline)
    icon.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
    icon.isHidden = symbol == nil
    icon.symbolConfiguration = .init(pointSize: 12, weight: .medium)
    icon.contentTintColor = .secondaryLabelColor
    label.font = .systemFont(ofSize: 13, weight: .medium)
    label.textColor = .secondaryLabelColor
    addSubview(icon)
    addSubview(label)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func updateLayer() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let accent = ProfileColor.accent
    outline.fillColor = accent.withAlphaComponent(active ? 0.22 : 0.1).cgColor
    outline.strokeColor = accent.withAlphaComponent(active ? 0.65 : 0.3).cgColor
    CATransaction.commit()
    label.textColor = active ? .labelColor : .secondaryLabelColor
    icon.contentTintColor = accent
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let rect = bounds.insetBy(dx: 0.5, dy: inset + 0.5)
    let radius: CGFloat = inset == 0 ? 10 : SidebarRowView.fillRadius
    outline.frame = bounds
    outline.path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    CATransaction.commit()
    let mid = bounds.height / 2
    if label.stringValue.isEmpty {
      icon.frame = PixelGrid.align(NSRect(x: (bounds.width - 16) / 2, y: mid - 8, width: 16, height: 16), in: self)
    } else if inset == 0 {
      // A tile: icon and title centred together.
      let width = min(ceil(label.intrinsicContentSize.width), bounds.width - 40)
      let x = (bounds.width - width - 22) / 2
      icon.frame = PixelGrid.align(NSRect(x: x, y: mid - 8, width: 16, height: 16), in: self)
      label.frame = NSRect(x: x + 22, y: mid - 10, width: width, height: 20)
    } else {
      icon.frame = PixelGrid.align(NSRect(x: 9, y: mid - 8, width: 16, height: 16), in: self)
      label.frame = NSRect(x: 35, y: mid - 10, width: bounds.width - 45, height: 20)
    }
  }
}

/// Whether a pinned tab or favorite is open: a tiny grey dot, like the Dock's running-app dot, that fades in when the
/// tab opens and out when it closes. Kept quiet on purpose (an accent dot with a glow and a pulse read as too loud).
/// Today's tabs are open by nature and get no dot.
final class TabResidency {
  private var entryID: UUID?
  private var live = false
  private let dot = CALayer()
  private weak var host: NSView?

  var showsDot: Bool { live && !dot.isHidden }

  func show(_ entry: SidebarEntry, in host: NSView) {
    attach(to: host)
    let wanted = entry.kind != .today && entry.isLive
    let woke = entry.id == entryID && !live && wanted
    let slept = entry.id == entryID && live && !wanted
    entryID = entry.id
    live = wanted
    host.effectiveAppearance.performAsCurrentDrawingAppearance {
      dot.backgroundColor = NSColor.secondaryLabelColor.cgColor
    }
    if woke {
      dot.isHidden = false
      fadeDot(to: 1)
    } else if slept {
      fadeDot(to: 0)
    } else {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      dot.isHidden = !wanted
      dot.opacity = 1
      CATransaction.commit()
    }
  }

  func placeDot(at centre: CGPoint) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    dot.position = centre
    CATransaction.commit()
  }

  private func attach(to host: NSView) {
    guard self.host !== host, let layer = host.layer else { return }
    self.host = host
    dot.bounds = CGRect(x: 0, y: 0, width: 3, height: 3)
    dot.cornerRadius = 1.5
    dot.isHidden = true
    dot.zPosition = 5
    layer.addSublayer(dot)
  }

  private func fadeDot(to value: Float) {
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 1 - value
    fade.toValue = value
    fade.duration = 0.25
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    dot.opacity = value
    CATransaction.commit()
    dot.add(fade, forKey: "fade")
  }
}

/// "Private", with glasses, in a small capsule in a private window's top row.
final class PrivateBadge: NSView {
  private let icon = NSImageView()
  private let label = NSTextField(labelWithString: "Private")

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.cornerRadius = 11
    layer?.backgroundColor = NSColor(srgbRed: 0.62, green: 0.48, blue: 1, alpha: 0.18).cgColor
    icon.image = NSImage(systemSymbolName: "eyeglasses", accessibilityDescription: nil)
    icon.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    icon.contentTintColor = NSColor(srgbRed: 0.78, green: 0.7, blue: 1, alpha: 1)
    label.font = .systemFont(ofSize: 12, weight: .semibold)
    label.textColor = NSColor(srgbRed: 0.85, green: 0.8, blue: 1, alpha: 1)
    addSubview(icon)
    addSubview(label)
    setAccessibilityLabel("Private window")
  }

  required init?(coder: NSCoder) { fatalError() }

  override var fittingSize: NSSize { NSSize(width: 8 + 18 + 4 + ceil(label.intrinsicContentSize.width) + 9, height: 22) }

  override func layout() {
    super.layout()
    icon.frame = NSRect(x: 8, y: (bounds.height - 14) / 2, width: 18, height: 14)
    label.frame = NSRect(x: 30, y: (bounds.height - 16) / 2, width: bounds.width - 36, height: 16)
  }
}

/// A button that shows the pointing hand, as links and web buttons do.
final class PointingButton: NSButton {
  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .pointingHand)
  }
}

// MARK: Drop edge

/// The hidden sidebar's edge as a drop target: a link, file or text dragged to the window's left edge brings the
/// sidebar out (no pointer moves reach Ray during a drag, so the peek's own watch never sees it), and the drop lands
/// in it (Arc's).
final class SidebarDropEdge: NSView {
  var onEnter: (() -> Void)?

  override init(frame: NSRect) {
    super.init(frame: frame)
    registerForDraggedTypes(SidebarView.droppedTypes)
  }

  required init?(coder: NSCoder) { nil }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard !SidebarView.droppedItems(sender.draggingPasteboard).isEmpty else { return [] }
    onEnter?()
    return []
  }

  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { [] }
}


/// The sidebar's list: a sideways two-finger swipe that starts on it changes Space (`SidebarView.spaceSwipe`) instead
/// of reaching the scroll view.
final class SpaceSwipeScrollView: NSScrollView {
  var onSwipe: ((NSEvent) -> Bool)?

  override func scrollWheel(with event: NSEvent) {
    if onSwipe?(event) == true { return }
    super.scrollWheel(with: event)
  }
}

extension NSView {
  /// Whether this view is what the pointer is over, not covered by something on top of it (the Library sheet over
  /// the tab list: a tracking area fires by geometry alone, so rows under the sheet lit up, the owner 2026-12-01).
  func isTopmost(at event: NSEvent) -> Bool {
    guard let window, event.window === window, let root = window.contentView,
          let hit = root.hitTest(root.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)
    else { return true }
    return hit === self || hit.isDescendant(of: self)
  }
}
