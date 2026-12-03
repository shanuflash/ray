import AppKit

final class SidebarEntry: Codable {
  enum Kind: String, Codable {
    case favorite
    case pinned
    case today
    /// A folder: no page, a title, and the items whose `parentID` is its id. In `pinned` it nests; in `today` it's one
    /// level and is a Chrome tab group underneath (`TabGroupSync`).
    case folder
  }

  let id: UUID
  var kind: Kind
  var pinnedURL: String?
  var url: String
  var title: String
  var lastActive: Date
  var tab: RayCoreTab?
  /// The folder this item sits in; nil at the top level and for favorites.
  var parentID: UUID?
  var isOpen: Bool?
  var color: String?
  var icon: String?
  var groupToken: String?
  // MARK: Tab use

  /// A tab a page opened behind it and never shown since: a close and the command bar pass it over until it's shown, and
  /// ⌃Tab puts it right after its opener (`switcherOrder`). Never saved.
  var unseen = false
  /// The tab whose page opened this one: Back with no history of its own closes this tab and goes back there. Dropped
  /// when the user types an address into it. Never saved.
  var openerID: UUID?

  var lastUsed: Date { unseen ? .distantPast : lastActive }

  // MARK: Names and saved fields

  private enum CodingKeys: String, CodingKey {
    case id, kind, pinnedURL, url, title, customTitle, lastActive, parentID, isOpen, color, icon
  }

  /// The tab's own name (the user's Rename…, or the import's), shown in place of the page's title. Never set from a
  /// page: page titles go to `title` only.
  var customTitle: String?
  static let nameLimit = 200

  /// A name as the user typed it: one line of plain text, trimmed, at most `nameLimit` characters; nil when nothing is left.
  static func name(from text: String) -> String? {
    let scalars = text.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : Character($0) }
    let line = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
    return line.isEmpty ? nil : String(line.prefix(nameLimit))
  }

  var isFolder: Bool { kind == .folder }

  static func folder(_ title: String, in parent: UUID?) -> SidebarEntry {
    let folder = SidebarEntry(kind: .folder, url: "", title: title)
    folder.pinnedURL = nil
    folder.parentID = parent
    folder.isOpen = true
    return folder
  }

  init(kind: Kind, url: String, title: String = "", id: UUID = UUID()) {
    self.id = id
    self.kind = kind
    self.url = url
    self.title = title
    pinnedURL = kind == .today ? nil : url
    lastActive = Date()
  }

  var isLive: Bool { tab.map { !$0.closed } ?? false }

  var currentURL: String {
    if let tab, !tab.closed, !tab.url.isEmpty { return tab.url }
    return url
  }

  var displayTitle: String {
    if let customTitle, !isFolder { return customTitle }
    return pageTitle
  }

  var pageTitle: String {
    if let tab, !tab.closed, !tab.title.isEmpty { return tab.title }
    return title.isEmpty ? AddressInput.display(for: currentURL) : title
  }

  var host: String {
    let host = URLComponents(string: currentURL)?.host ?? ""
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }

  func remember() {
    guard let tab, !tab.closed else { return }
    if !tab.url.isEmpty { url = tab.url }
    if !tab.title.isEmpty { title = tab.title }
  }

  // MARK: Duplicate

  /// Duplicate's copy: a new id in the same place, with the page, pinned page, name and look; never the tab or a Chrome
  /// group.
  func duplicate() -> SidebarEntry {
    let copy = SidebarEntry(kind: kind, url: isFolder ? url : currentURL, title: title)
    if let tab, !tab.closed, !tab.title.isEmpty { copy.title = tab.title }
    copy.pinnedURL = pinnedURL
    copy.parentID = parentID
    copy.isOpen = isOpen
    copy.color = color
    copy.icon = icon
    copy.customTitle = customTitle
    return copy
  }

  // MARK: Pinned page

  /// Whether a pinned tab or favorite shows another page than its own (the row's "/", Back to Pinned URL): the same
  /// address up to its path is the pinned page, whatever its query or fragment.
  var isAwayFromPinned: Bool {
    guard let pinnedURL else { return false }
    return Self.page(currentURL) != Self.page(pinnedURL)
  }

  private static func page(_ url: String) -> String {
    var components = URLComponents(string: url)
    components?.query = nil
    components?.fragment = nil
    var text = components?.string ?? url
    if text.hasSuffix("/") { text.removeLast() }
    return text
  }
}

final class SidebarState: Codable {
  static let todayLifetime: TimeInterval = 12 * 60 * 60

  /// The Spaces, in the footer's order: never empty. Each has its own pinned tabs, folders and Today.
  var spaces: [Space] = [Space(name: Space.firstName)]
  var currentSpaceID: UUID
  /// The default profile's favorites, shared by every Space on it.
  var defaultFavorites: [SidebarEntry] = []
  /// Favorites of the other profiles, by profile directory: favorites belong to a profile, so Spaces on it share them.
  var profileFavorites: [String: [SidebarEntry]] = [:]
  var profiles: [ProfileInfo] = [ProfileInfo(directory: nil, name: ProfileInfo.defaultName)]
  var sidebarHidden = false
  var fullScreen: Bool?
  /// Now `RaySettings.pageAddressBar`: an older file's value moves there once on load and is cleared.
  var pageToolbar: Bool?
  /// Now `RaySettings.minimalURL` (minimal = !fullAddress): an older file's value moves there once on load and is cleared.
  var fullAddress: Bool?

  init() {
    currentSpaceID = spaces[0].id
  }

  func spaces(on directory: String?) -> [Space] { spaces.filter { $0.profile == directory } }

  // MARK: Spaces

  var current: Space { spaces.first { $0.id == currentSpaceID } ?? spaces[0] }

  func space(id: UUID) -> Space? { spaces.first { $0.id == id } }

  func space(of entry: SidebarEntry) -> Space? {
    spaces.first { space in space.pinned.contains { $0 === entry } || space.today.contains { $0 === entry } }
  }

  var pinned: [SidebarEntry] {
    get { current.pinned }
    set { current.pinned = newValue }
  }

  var today: [SidebarEntry] {
    get { current.today }
    set { current.today = newValue }
  }

  /// The active tab of the Space on screen (each Space remembers its own).
  var activeEntryID: UUID? {
    get { current.activeEntryID }
    set { current.activeEntryID = newValue }
  }

  var favorites: [SidebarEntry] {
    get { favorites(profile: current.profile) }
    set { setFavorites(newValue, profile: current.profile) }
  }

  func favorites(profile: String?) -> [SidebarEntry] {
    guard let profile else { return defaultFavorites }
    return profileFavorites[profile] ?? []
  }

  func setFavorites(_ list: [SidebarEntry], profile: String?) {
    if let profile { profileFavorites[profile] = list } else { defaultFavorites = list }
  }

  var allFavorites: [SidebarEntry] { defaultFavorites + profileFavorites.keys.sorted().flatMap { profileFavorites[$0] ?? [] } }

  var allToday: [SidebarEntry] { spaces.flatMap(\.today) }

  var allEntries: [SidebarEntry] { allFavorites + spaces.flatMap { $0.pinned + $0.today } }

  var shownEntries: [SidebarEntry] { favorites + pinned + today }

  /// The profile an entry's page loads in: its Space's, or for a favorite the profile whose list holds it.
  func profileDirectory(of entry: SidebarEntry) -> String? {
    if let space = space(of: entry) { return space.profile }
    return profileFavorites.first { $0.value.contains { $0 === entry } }?.key
  }

  func entry(for tab: RayCoreTab) -> SidebarEntry? {
    allEntries.first { $0.tab === tab }
  }

  func entry(id: UUID) -> SidebarEntry? {
    allEntries.first { $0.id == id }
  }

  func remove(_ entry: SidebarEntry) {
    defaultFavorites.removeAll { $0 === entry }
    for key in profileFavorites.keys { profileFavorites[key]?.removeAll { $0 === entry } }
    for space in spaces {
      space.pinned.removeAll { $0 === entry }
      space.today.removeAll { $0 === entry }
      if space.activeEntryID == entry.id { space.activeEntryID = nil }
    }
  }

  // MARK: Saved form

  private enum CodingKeys: String, CodingKey {
    case spaces, currentSpaceID, favorites, profileFavorites, profiles, sidebarHidden, fullScreen, pageToolbar, fullAddress
    case pinned, today, activeEntryID
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    defaultFavorites = try c.decodeIfPresent(LossyList<SidebarEntry>.self, forKey: .favorites)?.items ?? []
    profileFavorites = (try? c.decodeIfPresent([String: LossyList<SidebarEntry>].self, forKey: .profileFavorites))?
      .map { $0.mapValues(\.items) } ?? [:]
    profiles = (try? c.decodeIfPresent([ProfileInfo].self, forKey: .profiles)) ?? []
    sidebarHidden = (try? c.decodeIfPresent(Bool.self, forKey: .sidebarHidden)) ?? false
    fullScreen = try? c.decodeIfPresent(Bool.self, forKey: .fullScreen)
    pageToolbar = try? c.decodeIfPresent(Bool.self, forKey: .pageToolbar)
    fullAddress = try? c.decodeIfPresent(Bool.self, forKey: .fullAddress)
    let saved = try c.decodeIfPresent(LossyList<Space>.self, forKey: .spaces)?.items
    if let saved, !saved.isEmpty {
      spaces = saved
    } else if c.contains(.spaces) {
      // Spaces that all failed to read are a damaged file, not one from before Spaces: never start it over empty.
      throw DecodingError.dataCorruptedError(forKey: .spaces, in: c, debugDescription: "no Space could be read")
    } else {
      // A file from before Spaces: everything goes into one Space.
      let first = Space(name: Space.firstName)
      first.pinned = try c.decodeIfPresent(LossyList<SidebarEntry>.self, forKey: .pinned)?.items ?? []
      first.today = try c.decodeIfPresent(LossyList<SidebarEntry>.self, forKey: .today)?.items ?? []
      first.activeEntryID = try? c.decodeIfPresent(UUID.self, forKey: .activeEntryID)
      spaces = [first]
    }
    // A Space id seen twice (a hand-edited file) keeps its first.
    var seen = Set<UUID>()
    spaces = spaces.filter { seen.insert($0.id).inserted }
    let wanted = try? c.decodeIfPresent(UUID.self, forKey: .currentSpaceID)
    let list = spaces
    currentSpaceID = wanted.flatMap { id in list.first { $0.id == id }?.id } ?? list[0].id
    // Favorites of a profile no Space uses any more stay (the profile's data does too); entries of a kind that
    // doesn't belong in a list move where they do.
    for space in spaces {
      for entry in space.pinned where entry.kind == .favorite { entry.kind = .pinned }
    }
    tidyProfiles()
  }

  /// The default profile first, one entry per directory, each valid and named, and an entry for every directory a Space
  /// uses (a file from before profiles had names: the first Space on it names it).
  func tidyProfiles() {
    var seen = Set<String>()
    var tidy = [profiles.first { $0.directory == nil } ?? ProfileInfo(directory: nil, name: ProfileInfo.defaultName)]
    for var info in profiles {
      guard let directory = info.directory.flatMap(Space.validProfile), seen.insert(directory).inserted else { continue }
      info.directory = directory
      info.name = ProfileInfo.name(from: info.name) ?? "Profile"
      info.color = info.color.flatMap(Space.validHex)
      tidy.append(info)
    }
    for space in spaces {
      guard let directory = space.profile, seen.insert(directory).inserted else { continue }
      tidy.append(ProfileInfo(directory: directory, name: space.name, color: space.color))
    }
    tidy[0].name = ProfileInfo.name(from: tidy[0].name) ?? ProfileInfo.defaultName
    tidy[0].color = tidy[0].color.flatMap(Space.validHex)
    tidy[0].source = nil
    profiles = tidy
  }

  func profileInfo(_ directory: String?) -> ProfileInfo? { profiles.first { $0.directory == directory } }

  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(spaces, forKey: .spaces)
    try c.encode(currentSpaceID, forKey: .currentSpaceID)
    try c.encode(defaultFavorites, forKey: .favorites)
    if !profileFavorites.isEmpty { try c.encode(profileFavorites, forKey: .profileFavorites) }
    try c.encode(profiles, forKey: .profiles)
    try c.encode(sidebarHidden, forKey: .sidebarHidden)
    try c.encodeIfPresent(fullScreen, forKey: .fullScreen)
    try c.encodeIfPresent(pageToolbar, forKey: .pageToolbar)
    try c.encodeIfPresent(fullAddress, forKey: .fullAddress)
  }

  // MARK: Pinned folders

  /// `pinned` holds folders and tabs in tree order: each folder is followed by everything inside it. `today` does too,
  /// one level deep.
  func section(of entry: SidebarEntry) -> [SidebarEntry] {
    let space = self.space(of: entry) ?? current
    return space.today.contains { $0 === entry } ? space.today : space.pinned
  }

  func isTodayFolder(_ entry: SidebarEntry) -> Bool {
    entry.isFolder && allToday.contains { $0 === entry }
  }

  var todayFolders: [SidebarEntry] { allToday.filter(\.isFolder) }

  func depth(of entry: SidebarEntry) -> Int {
    let list = section(of: entry)
    var depth = 0
    var parent = entry.parentID
    while let id = parent, let folder = list.first(where: { $0.id == id }), depth < 64 {
      depth += 1
      parent = folder.parentID
    }
    return depth
  }

  func isInside(_ entry: SidebarEntry, _ folder: SidebarEntry) -> Bool {
    let list = section(of: folder)
    var parent = entry.parentID
    var steps = 0
    while let id = parent, steps < 64 {
      if id == folder.id { return true }
      parent = list.first { $0.id == id }?.parentID
      steps += 1
    }
    return false
  }

  func block(of entry: SidebarEntry) -> [SidebarEntry] {
    guard entry.isFolder else { return [entry] }
    return [entry] + section(of: entry).filter { isInside($0, entry) }
  }

  /// Rebuilds a valid tree from parent links, keeping the order items appear in: drops links to missing folders or
  /// to non-folders, breaks cycles, and puts every folder's items right after it.
  func normalizePinned() {
    for space in spaces { space.pinned = Self.normalizedPinned(space.pinned) }
  }

  private static func normalizedPinned(_ pinned: [SidebarEntry]) -> [SidebarEntry] {
    let folders = Set(pinned.filter(\.isFolder).map(\.id))
    for entry in pinned {
      if entry.kind != .pinned && !entry.isFolder { entry.parentID = nil }
      if let parent = entry.parentID, !folders.contains(parent) || parent == entry.id { entry.parentID = nil }
    }
    for entry in pinned where entry.parentID != nil {
      var seen: Set<UUID> = [entry.id]
      var parent = entry.parentID
      while let id = parent {
        if !seen.insert(id).inserted {
          entry.parentID = nil
          break
        }
        parent = pinned.first { $0.id == id }?.parentID
      }
    }
    var children: [UUID?: [SidebarEntry]] = [:]
    for entry in pinned { children[entry.parentID, default: []].append(entry) }
    var ordered: [SidebarEntry] = []
    func add(_ parent: UUID?) {
      for entry in children[parent] ?? [] {
        ordered.append(entry)
        if entry.isFolder { add(entry.id) }
      }
    }
    add(nil)
    return ordered
  }

  /// Today's folders keep Chrome's rules: one level, each followed by its tabs, and gone once it holds no tab. A tab
  /// whose folder is missing (or isn't a Today folder) moves to the top level.
  func normalizeToday() {
    for space in spaces { space.today = Self.normalizedToday(space.today) }
  }

  private static func normalizedToday(_ today: [SidebarEntry]) -> [SidebarEntry] {
    let folders = Set(today.filter(\.isFolder).map(\.id))
    for entry in today {
      if entry.isFolder || entry.parentID.map({ !folders.contains($0) }) == true { entry.parentID = nil }
      if !entry.isFolder { entry.kind = .today }
    }
    let filled = Set(today.compactMap(\.parentID))
    var ordered: [SidebarEntry] = []
    for entry in today where entry.parentID == nil {
      if entry.isFolder {
        guard filled.contains(entry.id) else { continue }
        ordered.append(entry)
        ordered += today.filter { $0.parentID == entry.id }
      } else {
        ordered.append(entry)
      }
    }
    return ordered
  }

  func archiveStaleToday(now: Date = Date()) {
    for space in spaces {
      space.today.removeAll {
        !$0.isFolder && !$0.isLive && $0.id != space.activeEntryID
          && now.timeIntervalSince($0.lastActive) > Self.todayLifetime
      }
    }
    normalizeToday()
  }
}

final class SidebarStore {
  private let url: URL?
  private var pending: DispatchWorkItem?
  private let queue = DispatchQueue(label: "ray.sidebar.store", qos: .utility)

  init(directory: String?) {
    url = directory.map { URL(fileURLWithPath: $0).appendingPathComponent("Sidebar.json") }
  }

  /// The saved sidebar, or nil on a first run. A damaged file is kept aside and the last one that read loads instead
  /// (`SavedFile`); one that can't be moved aside turns saving off for this session rather than be written over.
  func load() -> SidebarState? {
    guard let url else { return nil }
    let read = SavedFile.read(url) { data -> (value: SidebarState, lossy: Bool)? in
      let decoder = JSONDecoder()
      let count = LossyCount()
      decoder.userInfo[LossyCount.key] = count
      guard let state = try? decoder.decode(SidebarState.self, from: data) else { return nil }
      return (state, count.dropped > 0)
    }
    writable = read.writable
    guard let state = read.value else { return nil }
    state.normalizePinned()
    state.normalizeToday()
    return state
  }

  private var writable = true

  func save(_ state: SidebarState) {
    guard url != nil, writable else { return }
    pending?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.write(state, now: false) }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
  }

  func saveNow(_ state: SidebarState) {
    pending?.cancel()
    pending = nil
    write(state, now: true)
  }

  private func write(_ state: SidebarState, now: Bool) {
    guard let url, writable else { return }
    state.allEntries.forEach { $0.remember() }
    guard let data = try? JSONEncoder().encode(state) else { return }
    if now {
      queue.sync { try? data.write(to: url, options: .atomic) }
    } else {
      queue.async { try? data.write(to: url, options: .atomic) }
    }
  }
}
