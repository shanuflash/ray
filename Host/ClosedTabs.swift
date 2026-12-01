import AppKit
import QuartzCore

struct ClosedTab {
  let id = UUID()
  let closedAt = CACurrentMediaTime()
  /// The sidebar entry it was. A pinned or favorite entry stays in the sidebar (closing only unloads it), so reopening
  /// brings that same row back to life; a Today entry is gone and comes back as a new one.
  let entryID: UUID
  let kind: SidebarEntry.Kind
  let index: Int
  let parentID: UUID?
  let pinnedURL: String?
  let url: String
  let title: String
  var customTitle: String?
  let favicon: NSImage?
  /// The key the engine's tab restore service holds the tab's back/forward list under (`ac_tab_restore_take`). Nil
  /// in a private window: the engine keeps nothing off the record, so those come back on their last page only.
  let restoreKey: String?
  /// The tabs one Clear Today closed share this: ⇧⌘T (and ⌘Z) brings them all back at once.
  var batch: UUID? = nil
  /// The Space it closed in (none for a favorite, every Space's): it reopens there while that Space exists.
  var spaceID: UUID? = nil

  var host: String {
    let host = URLComponents(string: url)?.host ?? ""
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }

  var menuTitle: String {
    let text = customTitle ?? (title.isEmpty ? AddressInput.display(for: url) : title)
    return text.count > 60 ? String(text.prefix(59)) + "…" : text
  }
}

/// The tabs closed in a window, newest last. The normal window's list is app-wide (`main`), so it outlives the window
/// (⌘N brings it back with its sidebar, and ⇧⌘T keeps walking back). Each private window has its own, in memory only.
/// Nothing here is ever written to disk.
final class ClosedTabs {
  static let main = ClosedTabs()
  /// As many as Chrome's tab restore service keeps (kMaxEntries), so older ones can still find their history.
  static let limit = 25

  private(set) var items: [ClosedTab] = []
  private var watchingHistory = false

  var isEmpty: Bool { items.isEmpty }

  func add(_ tab: ClosedTab) {
    items.append(tab)
    if items.count > Self.limit { items.removeFirst(items.count - Self.limit) }
  }

  func take(_ id: UUID? = nil) -> ClosedTab? {
    guard let at = id.map({ id in items.lastIndex { $0.id == id } }) ?? items.indices.last else { return nil }
    return items.remove(at: at)
  }

  func takeNext(inBatch batch: UUID) -> ClosedTab? {
    guard items.last?.batch == batch else { return nil }
    return items.removeLast()
  }

  /// A pinned or favorite row opened again by hand: its closed page is no longer one to bring back.
  func forget(entry id: UUID) { items.removeAll { $0.entryID == id } }

  /// Deleting history (Clear Browsing Data, or pages in History) takes the closed tabs with it, as it empties Chrome's
  /// own tab restore service: all of them for a time range, else the deleted pages. Normal profile only.
  func watchHistory(profile: RayCoreProfile) {
    guard !watchingHistory, !profile.offTheRecord else { return }
    watchingHistory = true
    EngineCalls.call("ac_history_watch", profile: profile) { _ in }
    EngineEvents.on("history.changed") { [weak self] payload in
      guard let self else { return }
      for change in payload["changes"] as? [[String: Any]] ?? [] where change["kind"] as? String == "deleted" {
        if change["all"] as? Bool != false {
          self.items.removeAll()
        } else {
          let urls = Set(change["urls"] as? [String] ?? [])
          self.items.removeAll { urls.contains($0.url) }
        }
      }
    }
  }
}

final class ClosedTabsMenu: NSObject, NSMenuDelegate, NSMenuItemValidation {
  static let shared = ClosedTabsMenu()
  static let shown = 10

  private var current: BrowserWindowController? { AppController.shared.current }

  func recentlyClosedItem() -> NSMenuItem {
    let menu = NSMenu(title: "Recently Closed")
    menu.delegate = self
    let item = NSMenuItem(title: "Recently Closed", action: nil, keyEquivalent: "")
    item.submenu = menu
    return item
  }

  /// ⇧⌘T: the last tab closed in this window, back where it was. With no window open it brings the normal window back,
  /// which still has its tabs (Chrome reopens the window you closed).
  @objc func reopenClosedTab(_ sender: Any?) {
    guard let controller = current else {
      AppController.shared.newWindow(nil)
      return
    }
    controller.reopenClosedTab()
  }

  @objc func reopenRecentlyClosed(_ sender: NSMenuItem) {
    guard let id = sender.representedObject as? UUID else { return }
    if current == nil { AppController.shared.newWindow(nil) }
    current?.reopenClosedTab(id)
  }

  private var list: ClosedTabs { current?.closedTabs ?? ClosedTabs.main }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(reopenClosedTab(_:)): return current == nil || !list.isEmpty
    default: return true
    }
  }

  func menuNeedsUpdate(_ menu: NSMenu) { fill(menu, from: list) }

  private func fill(_ menu: NSMenu, from list: ClosedTabs) {
    menu.removeAllItems()
    let recent = list.items.reversed().prefix(Self.shown)
    if recent.isEmpty {
      let none = NSMenuItem(title: "No Recently Closed Tabs", action: nil, keyEquivalent: "")
      none.isEnabled = false
      menu.addItem(none)
      return
    }
    for tab in recent {
      let item = NSMenuItem(title: tab.menuTitle, action: #selector(reopenRecentlyClosed(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = tab.id
      // The host only, never the full address (it can carry what the page put in its path or query).
      item.toolTip = tab.host.isEmpty ? nil : tab.host
      item.image = tab.favicon.map(Self.menuIcon)
      menu.addItem(item)
    }
  }

  private static func menuIcon(_ image: NSImage) -> NSImage {
    let size = NSSize(width: 16, height: 16)
    return NSImage(size: size, flipped: false) { rect in
      image.draw(in: rect)
      return true
    }
  }

  func pressRecentlyClosed(_ index: Int) -> Bool {
    guard let history = NSApp.mainMenu?.item(withTitle: "History")?.submenu,
          let menu = history.item(withTitle: "Recently Closed")?.submenu else { return false }
    menuNeedsUpdate(menu)
    guard menu.items.indices.contains(index), menu.items[index].action != nil else { return false }
    menu.performActionForItem(at: index)
    return true
  }

  func debug(for controller: BrowserWindowController) -> [String: Any] {
    let menu = NSMenu()
    fill(menu, from: controller.closedTabs)
    let probe = NSMenuItem(title: "", action: #selector(reopenClosedTab(_:)), keyEquivalent: "")
    return [
      "reopenEnabled": controller === current ? validateMenuItem(probe) : !controller.closedTabs.isEmpty,
      "items": menu.items.filter { $0.action != nil }.map { item -> [String: Any] in
        ["title": item.title, "tooltip": item.toolTip ?? "", "icon": item.image != nil]
      },
      "kinds": controller.closedTabs.items.reversed().map { "\($0.kind.rawValue):\($0.index)" },
    ]
  }
}

// MARK: Undo close tab

/// Edit › Undo and Redo are Ray's: outside text, ⌘Z undoes the sidebar's last organisation edit and ⇧⌘Z redoes it.
/// With Settings › Reopen closed tabs with ⌘Z on, ⌘Z also reopens closed tabs as ⇧⌘T does, in the order they and the
/// edits happened. With a text field of Ray's or an editable element of the page focused, or nothing of Ray's to undo,
/// it is Undo, sent on down the responder chain. Keys reach the page first, so a page that takes ⌘Z for its own undo
/// never gets here; Chrome's renderer leaves ⌘Z to the menu on the Mac.
final class UndoCloseTab: NSObject, NSMenuItemValidation {
  static let shared = UndoCloseTab()
  static let undo = Selector(("undo:"))
  static let redo = Selector(("redo:"))

  func install() {
    for selector in [Self.undo, Self.redo] { MainMenu.item(for: selector)?.target = self }
  }

  private var window: NSWindow? { NSApp.keyWindow ?? AppController.shared.current?.window }

  private var controller: BrowserWindowController? {
    guard let window, let controller = AppController.shared.windows.first(where: { $0.window === window }),
          !Self.editsText(window.firstResponder) else { return nil }
    return controller
  }

  var reopens: Bool { RaySettings.shared[.undoReopensClosedTab] && controller != nil }

  private var step: BrowserWindowController.UndoStep? { controller?.nextUndo(reopeningClosedTabs: reopens) }

  /// What takes `action` (undo or redo): in the window's responder chain (the page, else the window's own undo
  /// manager), as AppKit finds it for an item with no target.
  private func target(for action: Selector) -> NSResponder? {
    var responder = window?.firstResponder
    while let current = responder {
      if current.responds(to: action) { return current }
      responder = current.nextResponder
    }
    return nil
  }

  /// A text field or view of Ray's (its field editor), or the page with an editable element focused: Chrome's page view
  /// reports the focused element's text input type (`textInputType`, 0 for none).
  static func editsText(_ responder: NSResponder?) -> Bool {
    guard let responder else { return false }
    if responder is NSText { return true }
    let selector = NSSelectorFromString("textInputType")
    guard let page = NSClassFromString("RenderWidgetHostViewCocoa"), responder.isKind(of: page),
          responder.responds(to: selector) else { return false }
    typealias Getter = @convention(c) (AnyObject, Selector) -> Int32
    return unsafeBitCast(responder.method(for: selector), to: Getter.self)(responder, selector) != 0
  }

  @objc(undo:) func undoOrReopen(_ sender: Any?) {
    switch step {
    case .reopen: ClosedTabsMenu.shared.reopenClosedTab(sender)
    case .edit: controller?.undoSidebarEdit()
    case nil:
      if reopens { ClosedTabsMenu.shared.reopenClosedTab(sender) } else { forward(Self.undo, sender) }
    }
  }

  @objc(redo:) func redoEdit(_ sender: Any?) {
    if controller?.redoSidebarEdit() != true { forward(Self.redo, sender) }
  }

  private func forward(_ action: Selector, _ sender: Any?) {
    if let target = target(for: action) { NSApp.sendAction(action, to: target, from: sender) }
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    if item.action == Self.redo {
      if let name = controller?.nextRedoName {
        item.title = "Redo " + name
        return true
      }
      item.title = "Redo"
      return validateForwarded(item, Self.redo)
    }
    switch step {
    case .edit(let name), .reopen(let name):
      item.title = "Undo " + name
      return true
    case nil where reopens:
      item.title = "Undo Close Tab"
      let probe = NSMenuItem(title: "", action: #selector(ClosedTabsMenu.reopenClosedTab(_:)), keyEquivalent: "")
      return ClosedTabsMenu.shared.validateMenuItem(probe)
    case nil:
      item.title = "Undo"
      return validateForwarded(item, Self.undo)
    }
  }

  private func validateForwarded(_ item: NSMenuItem, _ action: Selector) -> Bool {
    guard let target = target(for: action) else { return false }
    typealias Validate = @convention(c) (AnyObject, Selector, NSMenuItem) -> ObjCBool
    for name in ["validateMenuItem:", "validateUserInterfaceItem:"] {
      let validate = NSSelectorFromString(name)
      if target.responds(to: validate) {
        return unsafeBitCast(target.method(for: validate), to: Validate.self)(target, validate, item).boolValue
      }
    }
    return true
  }

  var debug: [String: Any] {
    let item = MainMenu.item(for: Self.undo)
    let responder = window?.firstResponder
    var title = item?.title ?? ""
    var enabled = false
    if let item, item.target === self {
      enabled = validateMenuItem(item)
      title = item.title
    }
    let redo = MainMenu.item(for: Self.redo)
    var redoTitle = redo?.title ?? ""
    var redoEnabled = false
    if let redo, redo.target === self {
      redoEnabled = validateMenuItem(redo)
      redoTitle = redo.title
    }
    return [
      "target": item?.target === self, "reopens": reopens, "title": title, "enabled": enabled,
      "redoTitle": redoTitle, "redoEnabled": redoEnabled,
      "focus": responder.map { String(describing: type(of: $0)) } ?? "", "editsText": Self.editsText(responder),
    ]
  }
}
