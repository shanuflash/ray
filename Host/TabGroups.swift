import AppKit

/// Today folders as Chrome tab groups, so `chrome.tabGroups` and extensions see and drive them. The engine's tab strip
/// is the truth for what extensions do, Ray's sidebar for what the user does: each `tabs.strip` event is merged three
/// ways against the last one seen (only what changed in Chrome since is adopted), then whatever still differs is pushed
/// back with `ac_tabs_group`, so a stale event never undoes a change of Ray's.
///
/// Only Today tabs are ever in a group (Chrome never groups a pinned tab). Unloaded tabs aren't Chrome tabs, so a folder's
/// group holds its open tabs and is made when the first opens. Group ids change every run, so they're never saved.
final class TabGroupSync {
  struct Look: Equatable {
    var title: String
    var color: String
    var collapsed: Bool
  }

  private let profile: RayCoreProfile
  private let windowID: () -> Int32
  private let state: () -> SidebarState
  var onAdopt: ((String) -> Void)?

  private var seenTabs: [Int: String] = [:]
  private var seenGroups: [String: Look] = [:]
  /// Groups Ray took apart itself (a folder pinned or deleted): not adopted again if an event still shows them.
  private var released: Set<String> = []
  /// Groups Ray made in the last few seconds, with the look it gave them. Chrome's saved-tab-groups service writes back
  /// its own default look a moment after launch; that isn't a user change, so it's pushed over, not adopted.
  private var made: [String: (look: Look, at: Date)] = [:]
  private static let settleTime: TimeInterval = 5
  private var pending: [String: Any]?
  private static var watching = false

  init(profile: RayCoreProfile, windowID: @escaping () -> Int32, state: @escaping () -> SidebarState) {
    self.profile = profile
    self.windowID = windowID
    self.state = state
    EngineEvents.on("tabs.strip") { [weak self] payload in self?.received(payload) }
    if !Self.watching {
      Self.watching = true
      EngineCalls.call("ac_tabs_watch", profile: profile) { _ in }
    }
  }

  static func look(of folder: SidebarEntry) -> Look {
    Look(title: folder.title, color: FolderLook.chromeColor(folder.color), collapsed: !(folder.isOpen ?? true))
  }

  var debug: [[String: Any]] {
    seenGroups.sorted { $0.key < $1.key }.map { token, look in
      ["id": token, "title": look.title, "color": look.color, "collapsed": look.collapsed,
       "tabs": seenTabs.filter { $0.value == token }.keys.sorted()]
    }
  }

  // MARK: From Chrome

  private func received(_ payload: [String: Any]) {
    guard (payload["window"] as? NSNumber)?.int32Value == windowID(), payload["closed"] == nil else { return }
    // `ac_tabs_group` reports its own change from inside the call: take events on the next turn, newest only.
    let first = pending == nil
    pending = payload
    guard first else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self, let payload = self.pending else { return }
      self.pending = nil
      self.merge(payload)
    }
  }

  private func merge(_ payload: [String: Any]) {
    var tabs: [Int: String] = [:]
    for tab in payload["tabs"] as? [[String: Any]] ?? [] {
      if let id = (tab["tab"] as? NSNumber)?.intValue, let group = tab["group"] as? String, !group.isEmpty { tabs[id] = group }
    }
    var groups: [String: Look] = [:]
    for group in payload["groups"] as? [[String: Any]] ?? [] {
      guard let id = group["id"] as? String else { continue }
      groups[id] = Look(title: group["title"] as? String ?? "", color: group["color"] as? String ?? "grey",
                        collapsed: group["collapsed"] as? Bool ?? false)
    }
    let state = state()
    let today = Self.today(of: state)
    var adopted = false
    // Read again each time: a folder made for a group's first tab is there for its second.
    func folder(_ token: String) -> SidebarEntry? { Self.today(of: state).first { $0.isFolder && $0.groupToken == token } }

    // Groups that went away (the last tab left or closed): their folders are plain folders until a tab opens.
    for folder in today where folder.isFolder {
      if let token = folder.groupToken, groups[token] == nil, seenGroups[token] != nil { folder.groupToken = nil }
    }
    // A look changed in Chrome (an extension's `tabGroups.update`): the folder takes it.
    made = made.filter { Date().timeIntervalSince($0.value.at) < Self.settleTime }
    for (token, look) in groups where seenGroups[token] != look {
      guard let folder = folder(token), Self.look(of: folder) != look else { continue }
      if let mine = made[token], mine.look != look { continue }
      folder.title = look.title
      if FolderLook.chromeColor(folder.color) != look.color { folder.color = FolderLook.rayColor(chrome: look.color) }
      folder.isOpen = !look.collapsed
      adopted = true
    }
    // Tabs that joined or left a group in Chrome.
    for entry in today where !entry.isFolder && entry.isLive {
      let id = Int(entry.tab!.tabId)
      let now = tabs[id], before = seenTabs[id]
      guard now != before else { continue }
      if let now, !released.contains(now) {
        let target = folder(now) ?? makeFolder(now, look: groups[now], at: entry, in: state)
        if entry.parentID != target.id {
          entry.parentID = target.id
          adopted = true
        }
      } else if now == nil, let parent = entry.parentID, state.entry(id: parent)?.groupToken == before {
        entry.parentID = nil
        adopted = true
      }
    }
    seenTabs = tabs
    seenGroups = groups
    released.formIntersection(groups.keys)
    if adopted {
      state.normalizeToday()
      onAdopt?("tabGroups")
    } else {
      push()
    }
  }

  private func makeFolder(_ token: String, look: Look?, at entry: SidebarEntry, in state: SidebarState) -> SidebarEntry {
    let folder = SidebarEntry.folder(look?.title ?? "", in: nil)
    folder.color = FolderLook.rayColor(chrome: look?.color ?? "grey")
    folder.isOpen = !(look?.collapsed ?? false)
    folder.groupToken = token
    let space = state.space(of: entry) ?? state.current
    space.today.insert(folder, at: space.today.firstIndex { $0 === entry } ?? 0)
    return folder
  }

  /// Today in every Space on the default profile: Chrome's groups live in one profile's window.
  static func today(of state: SidebarState) -> [SidebarEntry] {
    state.spaces.filter { $0.profile == nil }.flatMap(\.today)
  }

  // MARK: To Chrome

  private var pushScheduled = false

  /// Makes Chrome's groups match the Today folders. Runs on the next run-loop turn, once for any number of calls: a change
  /// can come from inside Chrome's tab strip notification, where changing the strip trips TabStripModel's reentrancy CHECK.
  func push() {
    guard !pushScheduled else { return }
    pushScheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.pushScheduled = false
      self.pushNow()
    }
  }

  private func pushNow() {
    let window = windowID()
    guard window >= 0 else { return }
    let state = state()
    let today = Self.today(of: state)
    var claimed = Set<Int>()
    for folder in today where folder.isFolder {
      let members = today.filter { $0.parentID == folder.id && $0.isLive }.map { Int($0.tab!.tabId) }
      claimed.formUnion(members)
      let look = Self.look(of: folder)
      if let token = folder.groupToken {
        // Made, and Chrome's event not merged yet: wait for it.
        guard let now = seenGroups[token] else { continue }
        let missing = members.filter { seenTabs[$0] != token }
        if !missing.isEmpty || now != look {
          group(window, tabs: missing, token: token, look: now != look ? look : nil)
        }
      } else if !members.isEmpty {
        group(window, tabs: members, token: "new", look: look) { [weak self] token in
          folder.groupToken = token
          self?.made[token] = (look, Date())
        }
      }
    }
    let strays = seenTabs.keys.filter { id in
      !claimed.contains(id) && state.allEntries.contains { $0.isLive && Int($0.tab!.tabId) == id }
    }
    if !strays.isEmpty { group(window, tabs: strays.sorted(), token: "", look: nil) }
  }

  /// A Today folder leaving Today: its group is taken apart now, so the event that follows isn't read as a new group.
  func release(_ folder: SidebarEntry) {
    guard let token = folder.groupToken else { return }
    folder.groupToken = nil
    released.insert(token)
    let tabs = seenTabs.filter { $0.value == token }.keys.sorted()
    let window = windowID()
    if window >= 0, !tabs.isEmpty { group(window, tabs: tabs, token: "", look: nil) }
  }

  private func group(_ window: Int32, tabs: [Int], token: String, look: Look?, made: ((String) -> Void)? = nil) {
    var args: [String: Any] = ["window": Int(window), "tabs": tabs, "group": token]
    if let look {
      args["title"] = look.title
      args["color"] = look.color
      args["collapsed"] = look.collapsed
    }
    EngineCalls.call("ac_tabs_group", profile: profile, args: args) { reply in
      if let token = reply?["group"] as? String, !token.isEmpty { made?(token) }
    }
  }
}
