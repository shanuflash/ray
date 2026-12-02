import AppKit

final class BrowserWindowController: NSObject, RayCoreWindowDelegate, RayCoreTabDelegate, SidebarViewDelegate,
  CommandBarDelegate, FindBarDelegate, PageToolbarDelegate {
  enum CommandBarMode: String {
    case newTab
    case currentTab
  }

  private static let margin: CGFloat = 8
  static let logsState = TestEnvironment["RAY_LOG_STATE"] == "1"

  let coreWindow: RayCoreWindow
  /// The profile of the Space on screen (`// MARK: Spaces`): the default one, another Space's own, or a private
  /// window's off-the-record side.
  var profile: RayCoreProfile {
    didSet { if profile !== oldValue { extensions.profile = profile } }
  }
  var onClose: (() -> Void)?

  let root = WindowDragArea()
  /// The window's colour under everything: the Space's Window colour, cross-fading on a switch.
  let themeBackdrop = ThemeBackdropView()
  let sidebar = SidebarView()
  let floating = FloatingSidebarFrame()
  let pages = PageContainerView()
  let toolbar = PageToolbarView()
  var navigationSteps = 0
  var toolbarShown: Bool { RaySettings.shared[.pageAddressBar] }
  var commandBar: CommandBarView?
  var commandBarMode = CommandBarMode.newTab
  let history = HistoryCache()
  let searches = SearchSuggestions()
  let favicons = FaviconCache()
  let store: SidebarStore
  var state: SidebarState
  private(set) var groups: TabGroupSync!
  var newTabFolder: UUID?
  var loadingEntry: SidebarEntry?
  var peeking = false
  var peekEndWork: DispatchWorkItem?
  private(set) lazy var tabSwitcher = makeTabSwitcher()
  let tabPictures = TabPictures()
  /// Set while the switcher itself switches, so `select` doesn't treat it as the user going elsewhere.
  var switcherChoosing = false
  /// Page zoom: the host each tab was last settled for, by tab id, and the hosts zoomed in this private window (nothing
  /// a private window does goes to Settings.json).
  var zoomHosts: [Int32: String] = [:]
  var privateZoomed: Set<String> = []
  var applyingZoom = false
  var lastDownloadProgress: Double?
  lazy var dockSpring = Spring(value: state.sidebarHidden ? 0 : 1, response: 0.26, dampingRatio: 0.86) {
    [weak self] _ in self?.layout()
  }
  private static let fullScreenRowCenter: CGFloat = 24
  // Near the window's edge only: a wider strip opened it when reaching for the page's left side.
  static let revealWidth: CGFloat = 5
  static let outsideReach: CGFloat = 24
  static let holdSlack: CGFloat = 24
  static let peekInset: CGFloat = 5
  static let peekHideDelay: TimeInterval = 0.12
  var pointerMonitors: [Any] = []
  static let peekResponse: CGFloat = 0.14
  static let peekDamping: CGFloat = 0.805
  lazy var peekSpring = Spring(value: 0, response: Self.peekResponse, dampingRatio: Self.peekDamping) {
    [weak self] value in
    self?.layout()
    if value <= 0.001, self?.peeking == false { self?.finishPeek() }
  }

  var window: NSWindow { coreWindow.window }

  var activeEntry: SidebarEntry? { state.activeEntryID.flatMap(state.entry(id:)) }

  func owns(_ tab: RayCoreTab) -> Bool { state.entry(for: tab) != nil }
  var extensionsAnchor: NSView { siteControlsInSidebar ? sidebar.siteButton : toolbar.siteButton }

  var activeTab: RayCoreTab? { activeEntry.flatMap { $0.isLive ? $0.tab : nil } }

  var tabs: [RayCoreTab] { state.allEntries.compactMap { $0.isLive ? $0.tab : nil } }

  /// Every sidebar tab for the command bar's Switch to Tab rows, the sleeping ones too (most are after a relaunch): a
  /// sleeping tab's page is the address it will load.
  var barTabs: [BarTab] {
    state.allEntries.compactMap { entry in
      guard !entry.isFolder else { return nil }
      if entry.isLive, let tab = entry.tab {
        return BarTab(id: entry.id, tab: tab, url: tab.url, title: tab.title, favicon: tab.favicon)
      }
      guard !entry.url.isEmpty else { return nil }
      return BarTab(id: entry.id, tab: nil, url: entry.url, title: entry.title,
                    favicon: favicons.image(for: entry.url) ?? entry.pinnedURL.flatMap(favicons.image(for:)))
    }
  }

  /// The normal profile: this window's own, or the one a private window is the off-the-record side of.
  let mainProfile: RayCoreProfile
  var isPrivate: Bool { profile.offTheRecord }
  /// What ⇧⌘T walks back through. The normal window's list outlives the window; a private window has its own.
  let closedTabs: ClosedTabs
  /// Tabs the user is closing (⌘W, the row's close button, Clear), by entry: remembered once the engine has removed
  /// them, with the key their history went to the engine's tab restore service under.
  var userClosing: [UUID: (key: String?, favicon: NSImage?, batch: UUID?)] = [:]
  /// Batches of closed tabs that were a selection closed together (the rest are Clear Today's): ⌘Z names the step.
  var selectionCloseBatches = Set<UUID>()

  init(profile: RayCoreProfile, mainProfile: RayCoreProfile, store: SidebarStore) {
    self.profile = profile
    self.mainProfile = mainProfile
    self.store = store
    closedTabs = profile.offTheRecord ? ClosedTabs() : ClosedTabs.main
    state = store.load() ?? SidebarState()
    state.archiveStaleToday()
    coreWindow = RayCoreWindow(contentRect: NSRect(x: 0, y: 0, width: 1360, height: 860))
    super.init()
    groups = TabGroupSync(
      profile: profile, windowID: { [weak self] in self.map { $0.coreWindow.chromeWindowId(for: $0.isPrivate ? $0.profile : $0.mainProfile) } ?? -1 },
      state: { [weak self] in self?.state ?? SidebarState() })
    groups.onAdopt = { [weak self] event in self?.changed(event) }
    coreWindow.delegate = self
    coreWindow.activeProfile = profile
    configureWindow()
    sidebar.delegate = self
    sidebar.onExternalDrag = { [weak self] over in self?.externalDragChanged(over: over) }
    let host = coreWindow.hostView
    root.frame = host.bounds
    root.autoresizingMask = [.width, .height]
    root.wantsLayer = true
    themeBackdrop.frame = root.bounds
    themeBackdrop.autoresizingMask = [.width, .height]
    themeBackdrop.wantsLayer = true
    themeBackdrop.onAppearance = { [weak self] in self?.refreshBackdrop() }
    root.addSubview(themeBackdrop)
    root.addSubview(pages)
    toolbar.delegate = self
    root.addSubview(toolbar)
    root.addSubview(sidebar)
    root.addSubview(floating)
    floating.isHidden = true
    host.addSubview(root)
    NotificationCenter.default.addObserver(
      self, selector: #selector(hostResized), name: NSView.frameDidChangeNotification, object: root)
    for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(fullScreenChanged), name: name, object: window)
    }
    root.postsFrameChangedNotifications = true
    migrateLegacySettings()
    reloadSidebar()
    layout()
    installPointerMonitors()
    let center = NotificationCenter.default
    observeSettings()
    center.addObserver(self, selector: #selector(profileColorChanged), name: ProfileColor.didChange, object: nil)
    center.addObserver(self, selector: #selector(spaceLookChanged), name: SpaceLook.didChange, object: nil)
    startSpaces()
    center.addObserver(self, selector: #selector(windowResignedKey), name: NSWindow.didResignKeyNotification, object: window)
    // Zoom levels the engine already holds are the user's own; the default zoom only touches the rest.
    RaySettings.shared.adoptExistingZoom(profile: mainProfile) { [weak self] in self?.settleZoomOfAllTabs() }
    closedTabs.watchHistory(profile: profile)
  }

  deinit {
    pointerMonitors.forEach(NSEvent.removeMonitor)
    NotificationCenter.default.removeObserver(self)
  }

  private func configureWindow() {
    let frame = window.frame
    window.styleMask.insert(.fullSizeContentView)
    if window.frame != frame { window.setFrame(frame, display: false) }
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.title = isPrivate ? "Stingray — Private" : "Stingray"
    if isPrivate {
      // Private windows are always dark and purple-tinted, with a Private badge.
      window.appearance = NSAppearance(named: .darkAqua)
      sidebar.isPrivate = true
      floating.isPrivate = true
    }
    window.minSize = NSSize(width: 720, height: 460)
    window.backgroundColor = isPrivate ? SidebarColors.privateBackground : SidebarColors.background
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.animationBehavior = .none
    window.tabbingMode = .disallowed
    window.acceptsMouseMovedEvents = true
  }

  // MARK: Layout

  @objc private func hostResized() { layout() }

  @objc private func fullScreenChanged() {
    if !isFullScreen, let tab = pageFullscreenTab {
      fullScreenForPage = false
      tab.exitFullscreen()
    }
    layout()
    guard !closing, state.fullScreen != isFullScreen else { return }
    state.fullScreen = isFullScreen
    store.save(state)
  }

  var isFullScreen: Bool { window.styleMask.contains(.fullScreen) }

  private static let windowedRowCenter: CGFloat = 26

  func layout() {
    let bounds = root.bounds
    let margin = Self.margin
    // A page in full screen (`// MARK: Page full screen`) fills the window: nothing of Ray's around it.
    let fullPage = pageFillsWindow
    sidebar.isHidden = fullPage
    let width = sidebarWidth
    let shown = dockSpring.value
    let peek = peekSpring.value

    if peeking || peek > 0.001 {
      // A peeking sidebar being docked (⌘S) stays where it is: its card flattens against the window's edge while the page
      // makes room.
      let flat = dockingFromPeek ? min(max(shown, 0), 1) : 0
      let inset = (Self.peekInset * (1 - flat)).rounded()
      floating.flatten = flat
      floating.frame = NSRect(
        x: inset - (width + 12) * (1 - peek), y: inset, width: width, height: bounds.height - inset * 2)
      if dockingFromPeek {
        dockFrames += 1
        dockLeftmost = min(dockLeftmost, floating.frame.minX)
      }
      sidebar.frame = floating.bounds
      sidebar.trafficLightsCenterY = isFullScreen ? Self.fullScreenRowCenter : Self.windowedRowCenter
      sidebar.reservesTrafficLights = !isFullScreen
    } else {
      sidebar.frame = NSRect(x: -width * (1 - shown), y: 0, width: width, height: bounds.height)
      sidebar.trafficLightsCenterY = isFullScreen ? Self.fullScreenRowCenter : Self.windowedRowCenter
      sidebar.reservesTrafficLights = !isFullScreen
    }
    layoutResizeHandle(docked: peek <= 0.001 && shown >= 0.999)
    if fullPage { resizeHandle.isHidden = true }
    layoutDropEdge()
    let edge = isFullScreen ? margin * shown : margin
    let cardX = max(edge, width * shown)
    // Whole points only: Chrome's content layer follows the page by CALayer autoresizing, which rounds each step to a
    // point, so fractional sizes made the page creep a little further on every ⌘S.
    let left = cardX.rounded(), right = (bounds.width - edge).rounded()
    let bottom = edge.rounded()
    var top = (bounds.height - edge).rounded()
    toolbar.isHidden = !toolbarShown || fullPage
    sidebar.showsAddress = !toolbarShown || (sidebar.superview === floating && !dockingFromPeek)
    sidebar.showsSiteButton = !toolbarShown
    toolbar.showsFullAddress = fullAddressShown
    toolbar.showsLoadingWash = RaySettings.shared[.loadingProgress]
    // One load indicator: the page's own line only when the address bar above it is off, and neither when progress is off.
    pages.showsProgress = !toolbarShown && RaySettings.shared[.loadingProgress]
    if toolbarShown {
      let height = PageToolbarView.height
      toolbar.frame = NSRect(x: left, y: bounds.height - height, width: max(0, right - left), height: height)
      toolbar.navigation = 1 - shown
      if toolbar.navigation > 0.05 && toolbar.navigation < 0.95 { navigationSteps += 1 }
      top = (bounds.height - height).rounded()
    }
    pages.frame = fullPage ? bounds
      : NSRect(x: left, y: bottom, width: max(0, right - left), height: max(0, top - bottom))
    // Hidden pages sit out the frames of ⌘S and of a drag of the sidebar's edge, and take the size it settles at.
    pages.defersHiddenPages = dockSpring.isMoving || widthSpring.isMoving || resizeStart != nil
    pages.cornerRadius = fullPage ? 0 : isFullScreen ? PageContainerView.radius * shown : PageContainerView.radius
    if fullPage { pages.showsProgress = false }
    if let crashed = crashedPages.view, crashed.superview != nil {
      crashed.frame = pages.frame
      crashed.layer?.cornerRadius = pages.cornerRadius
    }
    shareIndicators.layout()
    permissions.update()
    layoutSiteControls()
    if let findBar {
      let size = FindBarView.size
      findBar.frame = NSRect(x: pages.frame.maxX - size.width - 12, y: pages.frame.maxY - size.height - 12,
                             width: size.width, height: size.height)
    }
    layoutNotes()
    layoutTabSwitcher()
    updateTrafficLights()
    if dockingFromPeek, !dockSpring.isMoving, shown >= 0.999 { finishDockFromPeek() }
  }

  private func updateTrafficLights() {
    for kind: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
      window.standardWindowButton(kind)?.isHidden = !isFullScreen
    }
  }

  // MARK: Page full screen

  /// The tab whose page asked for full screen (a video's button, YouTube's F): while it's shown it fills the window with
  /// nothing of Ray's around it, and the window goes full screen if it wasn't, coming back out when the page leaves it.
  private(set) var pageFullscreenTab: RayCoreTab?
  private var fullScreenForPage = false
  private var pageFullscreenSteps: [String] = []

  var pageFillsWindow: Bool { pageFullscreenTab != nil && pageFullscreenTab === activeTab }

  func window(_ window: RayCoreWindow, tab: RayCoreTab, didChangeFullscreen fullscreen: Bool) {
    if fullscreen {
      guard tab === activeTab else { return tab.exitFullscreen() }
      pageFullscreenTab = tab
      pageFullscreenSteps.append("entered")
      closeCommandBar(focus: false)
      panels.close()
      if peeking { endPeek(animated: false) }
      // Test instances stay out of the window's full screen: it would take over the screen.
      if !isFullScreen, !launchedInBackground {
        fullScreenForPage = true
        pageFullscreenSteps.append("windowIn")
        self.window.toggleFullScreen(nil)
      }
    } else if pageFullscreenTab === tab {
      pageFullscreenTab = nil
      pageFullscreenSteps.append("left")
      if fullScreenForPage {
        fullScreenForPage = false
        if isFullScreen {
          pageFullscreenSteps.append("windowOut")
          self.window.toggleFullScreen(nil)
        }
      }
    }
    layout()
    updateForcedPeek()
    logState("pageFullscreen")
  }

  func exitPageFullscreen(on event: NSEvent) -> Bool {
    guard event.type == .keyDown, event.keyCode == 53, let tab = pageFullscreenTab else { return false }
    tab.exitFullscreen()
    return true
  }

  var pageFullscreenDebug: [String: Any] {
    ["tab": pageFullscreenTab.map { Int($0.tabId) } ?? NSNull(), "fillsWindow": pageFillsWindow,
     "steps": pageFullscreenSteps,
     "pages": NSStringFromRect(pages.frame), "root": NSStringFromRect(root.bounds), "sidebarHidden": sidebar.isHidden]
  }

  // MARK: Extensions and downloads state
  private(set) lazy var extensions: ExtensionsController = {
    let controller = ExtensionsController(profile: profile, coreWindow: coreWindow)
    controller.onChange = { [weak self, weak controller] in
      guard let self, let controller else { return }
      self.logState("extensions")
    }
    controller.openPage = { [weak self] url in self?.openToday(url, after: nil, foreground: true) }
    return controller
  }()
  private(set) lazy var downloads: DownloadsController = {
    let controller = DownloadsController(profile: mainProfile, offTheRecord: isPrivate)
    controller.onChange = { [weak self] newlyWaiting in self?.downloadsChanged(newlyWaiting: newlyWaiting) }
    return controller
  }()
  var downloadsList: DownloadsListView?
  var notedDownload: String?

  // MARK: Library state
  var libraryMonitor: Any?
  var libraryTab: LibrarySheetView.Tab = .downloads

  // MARK: Bookmarks state
  /// The bookmarks panel above the sidebar's bookmark button; a peeking sidebar stays out while it's open.
  var bookmarksList: BookmarksPanelView?
  var lastBookmarkOpened: [String: Any]?
  var openAllAsked: Int?
  weak var openAllQuestion: PanelQuestion?

  // MARK: Arc import state
  var arcPrompt: (alert: NSAlert, data: ArcImport)?

  // MARK: Browser import state
  var importLog: [String: Any]?

  // MARK: Onboarding state
  var onboarding: OnboardingView?

  // MARK: Permission prompts state
  private(set) lazy var permissions: PermissionPrompts = {
    let prompts = PermissionPrompts()
    prompts.host = { [unowned self] in (self.root, self.pages.frame, self.activeTab) }
    prompts.onChange = { [weak self] in self?.logState("permission") }
    return prompts
  }()

  // MARK: Password prompts state
  private(set) lazy var passwords: PasswordPrompts = {
    let prompts = PasswordPrompts(controller: self)
    prompts.onChange = { [weak self] in self?.logState("passwordPrompt") }
    return prompts
  }()
  var autofillSuggestions: [String: Any]?

  // MARK: Autofill prompts state
  private(set) lazy var autofill: AutofillPrompts = {
    let prompts = AutofillPrompts(controller: self)
    prompts.onChange = { [weak self] in self?.logState("autofillPrompt") }
    return prompts
  }()

  // MARK: Page prompts state
  private(set) lazy var pageQuestions: PageQuestions = {
    let questions = PageQuestions(controller: self)
    questions.onChange = { [weak self] in self?.logState("pageQuestion") }
    return questions
  }()
  private(set) lazy var popups: BlockedPopups = {
    let popups = BlockedPopups(controller: self)
    popups.onChange = { [weak self] in self?.logState("blockedPopups") }
    return popups
  }()
  private(set) lazy var crashedPages: CrashedPages = {
    let pages = CrashedPages(controller: self)
    pages.onChange = { [weak self] in self?.logState("crashedPage") }
    return pages
  }()

  // MARK: Screen sharing state
  private(set) lazy var sharePicker: SharePicker = {
    let picker = SharePicker(controller: self)
    picker.onChange = { [weak self] in self?.logState("screenShare") }
    return picker
  }()
  private(set) lazy var shareIndicators: ShareIndicators = {
    let indicators = ShareIndicators(controller: self)
    indicators.onChange = { [weak self] in self?.logState("screenShare") }
    return indicators
  }()

  // MARK: Panels state
  private(set) lazy var panels: Panels = {
    let panels = Panels(host: root) { [weak self] in self?.floating }
    panels.onChange = { [weak self] in
      self?.logState("panels")
      // The share note gives the top centre to a panel and comes back when it's gone.
      if self?.panels.isOpen == false { self?.shareIndicators.refresh() }
    }
    panels.onOpen = { [weak self] frame in self?.notes.dismiss(overlapping: frame) }
    panels.onTabSwitch = { [weak self] in
      // A hovered link's address belongs to the tab left.
      self?.linkPreview.hide()
      self?.swipeIndicator.hide()
      // The tab shown now (once it's the active one): its share picker, the share note's words and the ring.
      DispatchQueue.main.async {
        self?.sharePicker.update()
        self?.shareIndicators.refresh()
      }
    }
    return panels
  }()

  // MARK: Notes state
  private(set) lazy var notes: Notes = {
    let notes = Notes(host: root)
    notes.onChange = { [weak self] in
      self?.linkPreview.notesChanged()
      self?.logState("notes")
    }
    return notes
  }()

  // MARK: Link preview state
  /// The link under the pointer, at the page's bottom left, over a download's note in that corner rather than under it.
  private(set) lazy var linkPreview: LinkPreview = {
    let preview = LinkPreview(host: root, below: { [weak self] in self?.floating }) { [weak self] trailing in
      self?.notes.settledFrame(at: trailing ? .bottomTrailing : .bottomLeading)
    }
    preview.onChange = { [weak self] in self?.logState("linkPreview") }
    return preview
  }()

  // MARK: Swipe indicator state
  private(set) lazy var swipeIndicator: SwipeIndicator = {
    let indicator = SwipeIndicator(host: root) { [weak self] in self?.floating }
    indicator.onChange = { [weak self] in self?.logState("swipeIndicator") }
    indicator.layout(in: pages.frame, radius: pages.cornerRadius)
    return indicator
  }()

  // MARK: Find in page state
  var findBar: FindBarView?
  weak var findTab: RayCoreTab?
  /// The last text searched in this window: ⌘F starts from it (selected) and ⌘G with the bar closed searches it again.
  var lastFindText = ""

  // MARK: Site controls state
  var siteControls: SiteControlsView?
  var siteControlsPanel: PanelHandle?
  /// Where popovers from the panel's actions (share, an extension's popup) hang once the panel has gone: the panel's
  /// top right, under the sliders button.
  let siteAnchor = NSView()
  var closing = false

  // MARK: Entries

  func reloadSidebar() {
    sidebar.show(favorites: state.favorites, pinned: state.pinned, today: state.today, active: activeEntry,
                 space: isPrivate ? nil : sidebarSpace(state.current), spaces: isPrivate ? [] : state.spaces.map(sidebarSpace),
                 spaceIndex: currentSpaceIndex)
    sidebar.showAddress(activeEntry)
    sidebar.setNavigation(canGoBack: canGoBack, canGoForward: canGoForward, backToolTip: backToolTip)
    updateToolbar()
  }

  var forcedOpen: Bool { state.sidebarHidden && activeEntry.map { !$0.isLive } ?? true }

  func updateForcedPeek() {
    if forcedOpen {
      if !peeking { beginPeek() }
    } else if peeking, peekForced {
      peekForced = false
      // An empty Space held the sidebar out; now a tab shows, the pointer decides as for any peek.
      if TestEnvironment.isTestBuild, let point = testPointer { pointer(at: point, appActive: true) } else {
        pointerMoved(screenPoint: NSEvent.mouseLocation)
      }
      if peekEndWork == nil, !pointerHoldsPeek { schedulePeekEnd() }
    }
    peekForced = forcedOpen
  }

  var peekForced = false
  var testPointer: NSPoint?
  var pointerHoldsPeek: Bool {
    let point: NSPoint
    if TestEnvironment.isTestBuild {
      guard let test = testPointer else { return false }
      point = test
    } else {
      let screen = NSEvent.mouseLocation
      point = NSPoint(x: screen.x - window.frame.minX, y: window.frame.maxY - screen.y)
    }
    return point.y >= 0 && point.y < root.bounds.height && point.x >= -Self.outsideReach
      && point.x < Self.peekInset + sidebarWidth + Self.holdSlack
  }

  func changed(_ event: String) {
    guard !closing else { return }
    state.normalizeToday()
    groups.push()
    updateForcedPeek()
    reloadSidebar()
    store.save(state)
    logState(event)
    if !isPrivate { NotificationCenter.default.post(name: Self.spacesDidChange, object: self) }
  }

  static let spacesDidChange = Notification.Name("RaySpacesDidChange")

  @discardableResult
  func openToday(_ url: String, after opener: SidebarEntry?, foreground: Bool) -> SidebarEntry {
    let entry = SidebarEntry(kind: .today, url: url)
    insertToday(entry, after: opener)
    load(entry, foreground: foreground)
    if foreground { select(entry) } else { changed("insert") }
    return entry
  }

  func insertToday(_ entry: SidebarEntry, after opener: SidebarEntry?, in chosen: Space? = nil) {
    // A tab a page opened goes into its opener's Space (a tab left playing in another Space can open one there).
    let space = chosen ?? opener.flatMap(state.space(of:)) ?? state.current
    // A tab opened from a tab in a Today folder joins that folder, as Chrome's tab groups do (so does New Tab in Folder's).
    if let opener, opener.kind == .today, let parent = opener.parentID {
      entry.parentID = parent
    } else if opener == nil, let folder = newTabFolder.flatMap({ id in space.today.first { $0.isFolder && $0.id == id } }) {
      newTabFolder = nil
      entry.parentID = folder.id
      space.today.insert(entry, at: (space.today.firstIndex { $0 === folder } ?? 0) + state.block(of: folder).count)
      return
    }
    var opener = opener
    // Settings › Open new tabs next to the active tab: one with no opener goes right after the active one (when that is
    // in Today; otherwise at the top as usual). Not into its folder: past the folder's tabs instead.
    if opener == nil, RaySettings.shared[.newTabNextToActive], let active = activeEntry, active.kind == .today {
      opener = active.parentID.flatMap { id in space.today.filter { $0.parentID == id }.last } ?? active
    }
    if let opener, opener.kind == .today, let index = space.today.firstIndex(where: { $0 === opener }) {
      space.today.insert(entry, at: index + 1)
    } else {
      space.today.insert(entry, at: 0)
    }
  }

  func load(_ entry: SidebarEntry, foreground: Bool) {
    guard !entry.isLive else { return }
    if entry.kind != .today { closedTabs.forget(entry: entry.id) }
    loadingEntry = entry
    let profile = coreProfile(for: entry)
    // A tab asleep since the last launch comes back with its back/forward list when the engine kept one for this page.
    let restored = savedHistory(of: entry).flatMap { coreWindow.restoreTab($0, profile: profile, foreground: foreground) }
    let tab = restored ?? coreWindow.openTab(entry.url, profile: profile, foreground: foreground)
    loadingEntry = nil
    if entry.tab !== tab { bind(entry, tab) }
  }

  func bind(_ entry: SidebarEntry, _ tab: RayCoreTab) {
    entry.tab = tab
    tab.delegate = self
    pages.attach(tab)
    keepHistory(of: entry, tab: tab)
  }

  /// `fromEngine`: the engine already made it its active tab (its `didActivate`): it isn't told again. Two tabs opened
  /// in
  /// front at once leave a stale activation of each in flight, and echoing them made the two flip forever.
  func select(_ entry: SidebarEntry, fromEngine: Bool = false) {
    if entry.isFolder {
      perform(.toggleFolder, on: entry)
      return
    }
    // A tab in another Space (Switch to Tab, ⌃Tab, Recently Closed): its Space comes first.
    if let space = state.space(of: entry), space !== state.current {
      guard enterSpace(space, then: { [weak self, weak entry] in
        if let self, let entry { self.select(entry) }
      }) else { return }
      // Its Space may remember this very tab: it's still a switch.
      state.activeEntryID = nil
    }
    load(entry, foreground: true)
    guard let tab = entry.tab, !tab.closed else { return }
    // The page left, pictured while it's still shown, for the ⌃Tab switcher's card.
    if let left = activeEntry, left !== entry { tabPictures.capture(left) }
    pages.show(tab)
    if !fromEngine { coreWindow.activate(tab) }
    let switched = state.activeEntryID != entry.id
    // Going to a tab by any other way ends a Ctrl+Tab in progress.
    if switched, !switcherChoosing { tabSwitcher.cancel("other switch") }
    if switched, findTab != nil, findTab !== tab { closeFind() }
    if switched { panels.tabSwitched() }
    if switched, let full = pageFullscreenTab, full !== tab { full.exitFullscreen() }
    // A click on a tab while the bar is open (the sidebar takes clicks through it) closes it, the active one's too.
    if switched || !fromEngine, commandBar != nil { closeCommandBar(focus: false) }
    if switched { iconPicker?.close() }
    // An extension's popup belongs to the tab it opened over.
    if switched { extensions.closePopup() }
    state.activeEntryID = entry.id
    if switched { permissions.update() }
    if switched { passwords.update() }
    if switched { pageQuestions.update() }
    if switched { popups.tabSwitched() }
    if switched { crashedPages.tabSwitched() }
    entry.lastActive = Date()
    entry.unseen = false
    if commandBar == nil { focusPage(tab) }
    if switched { changed("activate") }
  }

  func selectEntry(id: UUID) -> Bool {
    guard let entry = state.entry(id: id) else { return false }
    select(entry)
    return true
  }

  func showNothing() {
    state.activeEntryID = nil
    pages.showNothing()
    changed("activate")
  }

  /// The tab to show when the active one closes: Back's "Close Tab and Go Back" target, else the tab used before it:
  /// never one asleep while one is awake, one opened behind and never shown only when nothing else is open, and never
  /// one closing with it; the nearest neighbour breaks ties.
  func successor(closing entry: SidebarEntry) -> SidebarEntry? {
    let preferred = closingTo
    closingTo = nil
    if let preferred, state.entry(id: preferred.id) === preferred, !preferred.isFolder, preferred !== entry { return preferred }
    // Only tabs of the Space on screen (and its favorites): closing never takes you to another Space.
    let list = state.shownEntries.contains(where: { $0 === entry }) ? state.shownEntries : state.allEntries
    let index = list.firstIndex { $0 === entry } ?? 0
    let excluded = closingTogether.union([entry.id])
    let candidates = list.indices.sorted { abs($0 - index) < abs($1 - index) }.map { list[$0] }
      .filter { !$0.isFolder && !excluded.contains($0.id) }
    // A sleeping Today tab only when none is awake (after a relaunch most are asleep): never a blank page beside a full
    // Today. With only pinned tabs left nothing is shown, as Arc's empty card.
    let awake = candidates.filter(\.isLive)
    let open = awake.isEmpty ? candidates.filter { $0.kind == .today } : awake
    // `max(by:)` keeps the first of equals: the nearest.
    return open.filter { !$0.unseen }.max(by: { $0.lastActive < $1.lastActive }) ?? open.first
  }

  /// Set just before Back closes a tab a link opened: the tab to go back to.
  var closingTo: SidebarEntry?
  /// Tabs closing together (a selection, a folder's Close Tabs): none of them is shown after.
  var closingTogether: Set<UUID> = []

  // MARK: Closing

  /// ⌘W: closes the active tab, or every selected tab; with no tab open, the window.
  func closeActive() {
    if sidebar.selection.count > 1 { return performOnSelection(.close) }
    guard let entry = activeEntry else {
      // An empty Space while the window has others, or tabs it isn't showing: nothing to close. Only a window with nothing
      // left closes.
      if isPrivate || (state.spaces.count == 1 && state.shownEntries.isEmpty) { window.performClose(nil) }
      return
    }
    if entry.isLive {
      closeByUser(entry)
    } else if entry.kind == .today {
      rememberClosed(entry, key: nil, favicon: nil)
      state.remove(entry)
      changed("remove")
    }
  }

  // MARK: Sidebar undo state
  let sidebarUndo = SidebarUndo()

  // MARK: Row menus state
  var lastShared = 0

  // MARK: Picture in picture state
  /// What Chrome's picture-in-picture window did for this window's tabs, newest last: opened or closed, a video's or a
  /// document's, whether its tab was the one shown and whether Chrome's automatic picture in picture holds it.
  var pictureInPictureSteps: [[String: Any]] = []

  // MARK: History list state
  var historyList: HistoryListView?
  var historyPanel: PanelHandle?
  var historyButton: HistoryButton?
  var historyForward = false

  // MARK: Sidebar width state
  /// This window's width as it is now: the remembered one, a drag's (past a limit it stretches, with a rubber band) or
  /// the spring's on its way back. Whole points, as the page's frame must be.
  lazy var widthSpring = Spring(value: RaySettings.shared.sidebarWidth, response: Spring.response,
                                        dampingRatio: Spring.dampingRatio) { [weak self] _ in
    self?.layout()
    self?.noteResizeFrame()
  }
  /// The strip on the sidebar's edge that drags its width: over the sidebar and the page's edge, under a peeking
  /// sidebar, panels and notes.
  let resizeHandle = SidebarResizeHandle()
  var resizeStart: CGFloat?
  var resizeSteps = 0
  var resizeLongestStep: Double = 0
  var resizeOffGrid = 0
  var resizeSweep: [String: Any]?
  #if RAY_TEST_HOOKS
  var sweep: SidebarResizeSweep?
  #endif

  // MARK: Sidebar visibility state
  /// ⌘S on a peeking sidebar docks it in place: it's on its way from the floating card to the docked sidebar, still in
  /// `floating` until the dock spring settles.
  var dockingFromPeek = false
  var dockFrames = 0
  var dockLeftmost: CGFloat = 0

  // MARK: Drag to peek state
  /// The hidden sidebar's edge as a drop target (`SidebarDropEdge`): a drag from a page, Finder or anywhere that
  /// reaches the window's left edge brings the sidebar out, which then takes the drop and stays out while the drag is
  /// over it. Pointer moves never reach Ray during a drag, so the peek's own watch can't see it.
  lazy var dropEdge: SidebarDropEdge = {
    let edge = SidebarDropEdge(frame: .zero)
    edge.onEnter = { [weak self] in self?.dragReachedEdge() }
    return edge
  }()
  var dragPeeks = 0

  // MARK: Links from other apps

  /// Links and files from other apps (LinksFromApps), already through AddressInput: each a new Today tab, as if opened
  /// one after another, the last one active. A command bar in the way closes, so the page shows and has the focus.
  func openFromOtherApps(_ urls: [String]) {
    guard !urls.isEmpty else { return }
    closeCommandBar(focus: false)
    for (index, url) in urls.enumerated() {
      openToday(url, after: nil, foreground: index == urls.count - 1)
    }
  }

  // MARK: Preconnect state
  var preconnected: Set<String> = []
  var preconnects: [[String: Any]] = []

  // MARK: Pages

  func focusPage(_ tab: RayCoreTab) {
    window.makeFirstResponder(tab.view)
    tab.focus()
  }

  func toggleDevTools() {
    guard let tab = activeTab else { return }
    if tab.devToolsView == nil { tab.showDevTools() } else { tab.closeDevTools() }
  }

  func scrollSidebarList(to y: Double) { sidebar.debugScroll(to: CGFloat(y)) }
  func doubleClickSidebarSpace() -> Bool { sidebar.debugDoubleClickEmpty() }
  func dropOnSidebar(_ items: [SidebarDroppedItem], at point: NSPoint) -> Bool { sidebar.debugDrop(items, atWindowPoint: point) }

  // MARK: SidebarViewDelegate

  func sidebar(_ sidebar: SidebarView, select entry: SidebarEntry) { select(entry) }

  func sidebar(_ sidebar: SidebarView, perform action: SidebarRowAction, on entry: SidebarEntry) {
    perform(action, on: entry)
  }

  func sidebar(_ sidebar: SidebarView, move entry: SidebarEntry, to target: SidebarDropTarget) {
    move(entry, to: target)
  }

  // MARK: Pop-up windows state
  var popupAdoptions: [ObjectIdentifier: SidebarEntry] = [:]

  // MARK: Folder icon state
  var iconPicker: FolderIconPicker?

  // MARK: RayCoreWindowDelegate

  func window(_ window: RayCoreWindow, didInsert tab: RayCoreTab, opener: RayCoreTab?, disposition: String) {
    TestEnvironment.log("tab \(tab.tabId) inserted (\(disposition))")
    if state.entry(for: tab) != nil { return }
    if let entry = loadingEntry, entry.tab == nil {
      bind(entry, tab)
      return
    }
    // A tab coming from a pop-up window (Open as Tab, or a link the pop-up opened): its entry is waiting.
    if let entry = popupAdoptions.removeValue(forKey: ObjectIdentifier(tab)) {
      if entry.tab == nil { bind(entry, tab) }
      return
    }
    // A page's sized pop-up (`PopupWindow`): its own small window, never a tab here.
    if disposition == "popup", let opener {
      PopupWindow.open(tab, from: self, opener: state.entry(for: opener))
      return
    }
    let entry = SidebarEntry(kind: .today, url: tab.url)
    bind(entry, tab)
    let openerEntry = opener.flatMap(state.entry(for:))
    entry.openerID = openerEntry?.id
    insertToday(entry, after: openerEntry)
    // A page in a Space you aren't on opened it: it waits in that Space, unseen, and a note says where; you're never
    // pulled out of the Space you're in.
    if let space = openerEntry.flatMap(state.space(of:)), space !== state.current {
      entry.unseen = true
      changed("insert")
      offSpaceOpens += 1
      notes.show(Note("Opened in \(space.name)", icon: .symbol("plus.square.on.square"), key: "backgroundTab"))
      return
    }
    if disposition == "background_tab" {
      // Not used until it's shown: ⌃Tab and a close go to the tabs you were on first.
      entry.unseen = true
      changed("insert")
      // A link the page opened behind it (⌘-click, a middle click) says so; another one updates the note.
      if opener != nil {
        notes.show(Note("Opened in Background Tab", icon: .symbol("plus.square.on.square"), key: "backgroundTab"))
      }
    } else {
      select(entry)
    }
  }

  var offSpaceOpens = 0

  /// Rows whose tab Ray closes only to open it again elsewhere (another profile): they stay, unloaded.
  var keepOnRemove: Set<UUID> = []

  func window(_ window: RayCoreWindow, didRemove tab: RayCoreTab) {
    if tab === pageFullscreenTab { self.window(window, tab: tab, didChangeFullscreen: false) }
    ScreenShares.shared.forget(tab)
    LoadSweeps.shared.forget(tab)
    guard let entry = state.entry(for: tab) else { return }
    if closing {
      pages.detach(tab)
      if tab.delegate === self { tab.delegate = nil }
      return
    }
    pages.detach(tab)
    if tab.delegate === self { tab.delegate = nil }
    entry.remember()
    entry.tab = nil
    tabPictures.drop(entry.id)
    tabSwitcher.removed(entry)
    zoomHosts[tab.tabId] = nil
    if let closing = userClosing.removeValue(forKey: entry.id) {
      rememberClosed(entry, key: closing.key, favicon: closing.favicon, batch: closing.batch)
    }
    // Still active: closed without Ray picking first (by its page, an extension, Chrome), so pick now, while the entry
    // still has its place for the nearest-neighbour tie.
    let next = state.activeEntryID == entry.id ? successor(closing: entry) : nil
    let wasActive = state.activeEntryID == entry.id
    if entry.kind == .today, keepOnRemove.remove(entry.id) == nil {
      state.remove(entry)
    } else if entry.kind != .today, let pinnedURL = entry.pinnedURL {
      entry.url = pinnedURL
    }
    if wasActive {
      if let next { select(next) } else { showNothing() }
    }
    changed("remove")
    crashedPages.update()
    sharePicker.update()
  }

  func window(_ window: RayCoreWindow, didActivate tab: RayCoreTab) {
    // Chrome's own pick after a close can be a tab of another Space: never a reason to change Space.
    if let entry = state.entry(for: tab), entry.id != state.activeEntryID,
       state.space(of: entry).map({ $0 === state.current }) ?? true {
      select(entry, fromEngine: true)
    }
  }

  func window(_ window: RayCoreWindow, devToolsDidChangeFor tab: RayCoreTab, view devToolsView: NSView?) {
    if tab === activeTab { pages.setDevTools(devToolsView) }
    logState("devTools")
  }

  func window(_ window: RayCoreWindow, preHandleKeyEvent event: NSEvent) -> Bool {
    if exitPageFullscreen(on: event) { return true }
    return Shortcuts.isReserved(event) && (NSApp.mainMenu?.performKeyEquivalent(with: event) ?? false)
  }

  func window(_ window: RayCoreWindow, handleKeyEvent event: NSEvent) -> Bool {
    event.type == .keyDown && (NSApp.mainMenu?.performKeyEquivalent(with: event) ?? false)
  }

  func windowShouldClose(_ window: RayCoreWindow) -> Bool {
    // Settings › General › Warn before closing a window with several tabs: its sheet closes the window again.
    guard CloseWarnings.allowsClose(self) else { return false }
    prepareForQuit()
    DispatchQueue.main.async { [weak self] in self?.onClose?() }
    return true
  }

  func windowDidCancelClose(_ window: RayCoreWindow) {
    guard !AppController.shared.quitting, self.window.isVisible else { return }
    resumeAfterCancelledQuit()
    AppController.shared.windowCloseCancelled(self)
  }

  // MARK: RayCoreTabDelegate

  private func tabChanged(_ tab: RayCoreTab, event: String) {
    guard !closing, let entry = state.entry(for: tab) else { return }
    entry.remember()
    sidebar.refresh(entry)
    if entry.id == state.activeEntryID {
      // A navigation to another site leaves the panel showing the old one's settings.
      panels.navigated(to: tab.committedOrigin)
      sidebar.showAddress(entry)
      sidebar.setNavigation(canGoBack: canGoBack, canGoForward: canGoForward, backToolTip: backToolTip)
      updateToolbar()
    }
    store.save(state)
    logState(event)
  }

  func tab(_ tab: RayCoreTab, didFindMatches count: Int32, active: Int32, final: Bool) {
    guard tab === findTab, let findBar else { return }
    findBar.setMatches(Int(count), active: Int(active))
    if final { logState("find") }
  }

  func tabDidChangeTitle(_ tab: RayCoreTab) { tabChanged(tab, event: "title") }
  func tabDidChangeURL(_ tab: RayCoreTab) {
    // Chrome's own settings page moved itself to Appearance (its left menu does that in place): Ray's window is
    // Appearance, so the tab goes back to where it was and the window opens.
    if !closing, let entry = state.entry(for: tab), let pane = AddressInput.nativeSettingsPane(for: tab.url) {
      leaveNativeSettings(tab, entry, pane: pane)
      return
    }
    tabChanged(tab, event: "url")
  }
  func tabDidChangeFavicon(_ tab: RayCoreTab) { tabChanged(tab, event: "favicon") }
  func tabDidChangeNavigationState(_ tab: RayCoreTab) { tabChanged(tab, event: "navigation") }
  func tabDidChangeSecurity(_ tab: RayCoreTab) { tabChanged(tab, event: "security") }

  func tabDidCommitDocument(_ tab: RayCoreTab) {
    // A document the page navigated to by itself gets its sweep from here.
    LoadSweeps.shared.documentCommitted(tab)
    popups.committed(tab)
    if tab === activeTab { updateToolbarLoading() }
    // JumpCloud's login page, with Settings › Passwords' JumpCloud Go relay on: never from a private window.
    if !isPrivate { JumpCloudRelay.shared.documentCommitted(tab, in: self) }
    // On the next turn of the run loop, by which time the engine has set its own zoom for the new page.
    DispatchQueue.main.async { [weak self, weak tab] in
      guard let self, let tab else { return }
      RaySettings.shared.adoptExistingZoom(profile: self.mainProfile) { [weak self, weak tab] in
        if let self, let tab { self.settleZoom(of: tab) }
      }
    }
  }

  func tabDidChangeZoom(_ tab: RayCoreTab) {
    noteZoomChanged(tab)
    if tab === zoomIndicatorTab { showZoomIndicator(for: tab) }
  }

  func tabDidChangeLoading(_ tab: RayCoreTab) {
    LoadSweeps.shared.loadingChanged(tab)
    crashedPages.loading(tab)
    pages.updateProgress(for: tab)
    // After the sweep knows of the load: the address shown with it is drawn mid-sweep, never as a load without one.
    showPendingAddress(of: tab)
    if tab === activeTab { updateToolbarLoading() }
    if !tab.loading { TestEnvironment.log("tab \(tab.tabId) loaded \(tab.url)") }
    if tab === activeTab { logState("loading") }
  }

  /// A navigation's address shows from its start, as Chrome's omnibox shows it (a typed address, a new tab's first page; a
  /// link in the same tab keeps the old address until it commits): the engine says the URL changed only when a navigation
  /// finishes. A load starting or its progress (reset when another navigation starts mid-load) is when to look.
  private func showPendingAddress(of tab: RayCoreTab) {
    guard tab.loading, let entry = state.entry(for: tab), !tab.url.isEmpty, tab.url != entry.url else { return }
    tabChanged(tab, event: "url")
  }

  func tabDidChangeProgress(_ tab: RayCoreTab) {
    LoadSweeps.shared.progressChanged(tab)
    pages.updateProgress(for: tab)
    showPendingAddress(of: tab)
    if tab === activeTab {
      updateToolbarLoading()
      logState("progress")
    }
  }

  func tab(_ tab: RayCoreTab, didFailLoad url: String, code: Int32, description text: String) {
    TestEnvironment.log("tab \(tab.tabId) failed \(url) (\(code) \(text))")
  }

  func tab(
    _ tab: RayCoreTab, didReceivePageMessage kind: String, json: String, frame frameId: String, main: Bool,
    origin: String
  ) {
    if kind == "hello" && main { TestEnvironment.log("page channel ready in tab \(tab.tabId) (\(origin))") }
    if kind == "jumpCloudFlow" && main && !isPrivate { JumpCloudRelay.shared.flowReported(tab, json: json, origin: origin) }
    if kind == "displayMedia" { sharePicker.asked(json, tab: tab, frame: frameId, origin: origin) }
  }

  // MARK: Settings state
  var settingObservations: [SettingsObservation] = []

  // MARK: Page zoom state
  weak var zoomIndicatorTab: RayCoreTab?

  // MARK: Page commands state
  var lastChromeCommand: (name: String, ran: Bool)?

  // MARK: Spaces state
  var spaceProfiles: [String: RayCoreProfile] = [:]
  var loadingProfiles: [String: [(RayCoreProfile?) -> Void]] = [:]
  var spaceEditor: SpaceCreateView?
  var spaceSubPanel: PanelHandle?
  weak var spaceTheme: SpaceThemePanel?
  weak var newProfileCard: NewProfileCard?
  var spaceEditing: (space: Space, original: SpaceDraft, previous: UUID?)?
  var spaceSwitches = 0
  var spaceQuestion: PanelQuestion?
  var lastSpaceQuestion: [String: Any]?
  var spaceLookAnimates = false

  // MARK: Profiles state
  var deletedProfiles: [[String: Any]] = []
}
