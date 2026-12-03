import AppKit

enum TestCommands {
  private static var buffer = ""

  static func start() {
    guard TestEnvironment["RAY_TEST_COMMANDS"] == "1" else { return }
    TabSwitcher.controlIsHeld = { syntheticControl || NSEvent.modifierFlags.contains(.control) }
    FileHandle.standardInput.readabilityHandler = { handle in
      guard let text = String(data: handle.availableData, encoding: .utf8), !text.isEmpty else {
        handle.readabilityHandler = nil
        return
      }
      DispatchQueue.main.async { receive(text) }
    }
  }

  private static func receive(_ text: String) {
    buffer += text
    while let newline = buffer.firstIndex(of: "\n") {
      let line = String(buffer[..<newline])
      buffer.removeSubrange(...newline)
      run(line)
    }
  }

  private static func key(_ argument: String, in window: NSWindow?) -> String {
    let parts = argument.split(separator: " ").map(String.init)
    guard let window, let character = parts.first, let code = keyCodes[character] else { return "usage: key <char> [cmd shift opt ctrl]" }
    var flags: NSEvent.ModifierFlags = []
    if parts.contains("cmd") { flags.insert(.command) }
    if parts.contains("shift") { flags.insert(.shift) }
    if parts.contains("opt") { flags.insert(.option) }
    if parts.contains("ctrl") { flags.insert(.control) }
    // The switcher reads Control from the keyboard; a synthetic press holds it until `key ctrlup`.
    if flags.contains(.control) { syntheticControl = true }
    // `keywin`: make the window key first (without ordering it front), so the press takes AppKit's real key path.
    if parts.contains("keywin") { window.makeKey() }
    // A real keyboard reports the shifted character (⇧⌘C arrives as "C"), even ignoring modifiers.
    let typed = typedCharacters[character] ?? character
    let shown = flags.contains(.shift) ? typed.uppercased() : typed
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      guard let event = NSEvent.keyEvent(
        with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, characters: shown, charactersIgnoringModifiers: shown,
        isARepeat: false, keyCode: code) else { return "no event" }
      // keywin presses go through the event queue, as real keystrokes do (local event monitors see them there).
      if parts.contains("keywin") { NSApp.postEvent(event, atStart: false) } else { NSApp.sendEvent(event) }
    }
    return "ok"
  }

  private static let keyCodes: [String: UInt16] = ["s": 1, "t": 17, "w": 13, "l": 37, "r": 15, "d": 2, "c": 8, "f": 3, "g": 5, "n": 45, "esc": 53, "tab": 48, ",": 43, "=": 24, "-": 27,
                                                     "0": 29, "1": 18, "p": 35, "u": 32, "y": 16, "z": 6, "k": 40, "j": 38, "q": 12, "h": 4, "m": 46,
                                                     "e": 14, "o": 31, "b": 11, "space": 49, "left": 123, "right": 124, "return": 36, "delete": 51, "fwddelete": 117, "f5": 96, "3": 20,
                                                     "up": 126, "down": 125, "v": 9]

  /// What a key types when it isn't its own name.
  private static let typedCharacters: [String: String] = [
    "tab": "\t", "esc": "\u{1b}", "space": " ", "delete": "\u{7f}", "return": "\r",
    "left": String(Character(UnicodeScalar(UInt32(NSLeftArrowFunctionKey))!)),
    "right": String(Character(UnicodeScalar(UInt32(NSRightArrowFunctionKey))!)),
    "fwddelete": String(Character(UnicodeScalar(UInt32(NSDeleteFunctionKey))!)),
    "up": String(Character(UnicodeScalar(UInt32(NSUpArrowFunctionKey))!)),
    "down": String(Character(UnicodeScalar(UInt32(NSDownArrowFunctionKey))!)),
    "f5": String(Character(UnicodeScalar(UInt32(NSF5FunctionKey))!)),
  ]

  /// `shortcuts type <key> [cmd shift opt ctrl]`: a key press in `window`, as the shortcut editor's key monitor gets it.
  private static func shortcutKeyEvent(_ argument: String, in window: NSWindow?) -> NSEvent? {
    let parts = argument.split(separator: " ").map(String.init)
    guard let window, let character = parts.first, let code = keyCodes[character] else { return nil }
    var flags: NSEvent.ModifierFlags = []
    if parts.contains("cmd") { flags.insert(.command) }
    if parts.contains("shift") { flags.insert(.shift) }
    if parts.contains("opt") { flags.insert(.option) }
    if parts.contains("ctrl") { flags.insert(.control) }
    let typed = typedCharacters[character] ?? character
    let shown = flags.contains(.shift) ? typed.uppercased() : typed
    return NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber, context: nil, characters: shown, charactersIgnoringModifiers: shown,
      isARepeat: false, keyCode: code)
  }

  /// `appopen link <url> …`: each URL as another app sends a link, a GetURL Apple Event (to this process only, so no
  /// other app is involved and nothing asks for Automation access); AppKit's own handler hands it to
  /// `application(_:open:)`. `appopen files <path> …`: the paths in one Open Documents event, as Finder sends them.
  /// `appopen direct <url> …`: all URLs in one `application(_:open:)` call with no event behind it.
  private static func openFromOtherApp(_ argument: String) -> String {
    let words = argument.split(separator: " ").map(String.init)
    guard let kind = words.first, words.count > 1 else { return "usage: appopen link|files|direct <url or path> …" }
    let items = Array(words.dropFirst())
    let me = NSAppleEventDescriptor(processIdentifier: ProcessInfo.processInfo.processIdentifier)
    func send(_ event: NSAppleEventDescriptor) -> Bool {
      (try? event.sendEvent(options: [.noReply], timeout: 5)) != nil
    }
    switch kind {
    case "link":
      for item in items {
        let event = NSAppleEventDescriptor(
          eventClass: AEEventClass(kInternetEventClass), eventID: AEEventID(kAEGetURL), targetDescriptor: me,
          returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(string: item), forKeyword: keyDirectObject)
        if !send(event) { return "not sent" }
      }
    case "files":
      let event = NSAppleEventDescriptor(
        eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenDocuments), targetDescriptor: me,
        returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
      let list = NSAppleEventDescriptor.list()
      for (index, item) in items.enumerated() {
        list.insert(NSAppleEventDescriptor(fileURL: URL(fileURLWithPath: item)), at: index + 1)
      }
      event.setParam(list, forKeyword: keyDirectObject)
      if !send(event) { return "not sent" }
    case "direct":
      AppController.shared.application(NSApp, open: items.compactMap { URL(string: $0) })
    default: return "usage: appopen link|files|direct <url or path> …"
    }
    return "ok"
  }

  /// `onscreen on|off`: puts the hidden test window on whatever Space is showing (a full-screen one too), almost fully
  /// transparent and click-through, without activating Ray: checks of what pages draw need a window on screen, or
  /// Chrome treats its pages as occluded and draws nothing. `off` puts it back.
  private static var offScreenLook: (NSWindow.CollectionBehavior, CGFloat, NSWindow.Level, Bool)?
  private static func onScreen(_ argument: String, _ window: NSWindow?) -> String {
    guard let window else { return "no window" }
    if argument == "on" || argument == "show" {
      if offScreenLook == nil {
        offScreenLook = (window.collectionBehavior, window.alphaValue, window.level, window.ignoresMouseEvents)
      }
      // Only an accessory app's windows can join another app's full-screen Space.
      NSApp.setActivationPolicy(.accessory)
      window.collectionBehavior.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary])
      // `show`: fully opaque, for screenshots of the window (still click-through, never activated).
      window.alphaValue = argument == "show" ? 1 : 0.02
      window.ignoresMouseEvents = true
      // Above full-screen overlays such as the screenshot tool's, which would leave it covered.
      window.level = .statusBar
      window.orderFrontRegardless()
    } else if let (behavior, alpha, level, ignores) = offScreenLook {
      offScreenLook = nil
      NSApp.setActivationPolicy(.regular)
      window.collectionBehavior = behavior
      window.alphaValue = alpha
      window.level = level
      window.ignoresMouseEvents = ignores
      window.orderBack(nil)
    }
    return "ok"
  }

  /// `key ctrlup`: Control let go, as a real keyboard reports it (through the event queue, where local monitors see it).
  private static var syntheticControl = false

  private static func releaseControl(in window: NSWindow?) -> String {
    syntheticControl = false
    guard let window, let event = NSEvent.keyEvent(
      with: .flagsChanged, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
      isARepeat: false, keyCode: 59) else { return "no event" }
    NSApp.postEvent(event, atStart: false)
    return "ok"
  }

  // MARK: Settings

  /// `setting <id> <value>`: any setting in the catalog, its value parsed by its type, through `RaySettings.apply`
  /// (the call the Settings window's own controls make); `default` for its default. A value it refuses is a usage
  /// error. `settings open [pane]|search <text>|choose <n>|key <k>|asapp on|off|close|link|press|snap|catalog` drive
  /// the window itself, or list the catalog.
  private static func setting(_ argument: String) -> String {
    let words = argument.split(separator: " ", maxSplits: 1).map(String.init)
    guard words.count == 2, RaySettings.shared.apply(id: words[0], words[1]) else {
      return "usage: setting <\(AnySettingKey.all.map(\.id).joined(separator: "|"))> <value>"
    }
    return "ok"
  }

  private static func settingsWindow(_ argument: String) -> String {
    let words = argument.split(separator: " ", maxSplits: 1).map(String.init)
    let window = SettingsWindowController.shared
    switch words.first {
    case "open":
      // `settings open`: as ⌘, does; `settings open <pane>`: as `ray://settings/<pane>` does.
      if words.count == 2 {
        guard window.open(paneNamed: words[1]) else { return "no such pane" }
      } else {
        window.show()
      }
    case "search":
      // What the sidebar's search field holds, as if typed (`settings search` alone clears it).
      _ = window.search(words.count == 2 ? words[1] : "")
    case "choose":
      guard words.count == 2, let index = Int(words[1]), window.chooseResult(index) else { return "no such result" }
    case "key":
      guard words.count == 2, window.searchKey(words[1]) else { return "usage: settings key up|down|enter|escape" }
    case "asapp":
      // Lists panes and rows as Ray.app does (unbuilt rows and empty panes hidden), or back to a test build's all.
      guard words.count == 2, let on = Bool(settingText: words[1]) else { return "usage: settings asapp on|off" }
      window.lookLikeRayApp(on)
    case "close": SettingsWindowController.shared.close()
    case "return":
      // Return in the Settings window, through the event queue (a question's panel answers it there).
      return key("return keywin", in: NSApp.windows.first { $0.delegate === SettingsWindowController.shared && $0.isVisible })
    case "link": if !SettingsWindowController.shared.pressAllSettings() { return "no window" }
    case "press":
      guard words.count == 2, SettingsWindowController.shared.press(words[1].split(separator: " ").map(String.init)) else {
        return "no such control"
      }
    case "snap":
      guard words.count == 2, SettingsWindowController.shared.snapshot(to: words[1]) else { return "no window" }
    case "catalog":
      // One line of JSON: every setting, what it is, and its value now (as text).
      guard let data = try? JSONSerialization.data(withJSONObject: AnySettingKey.catalogDebug(RaySettings.shared), options: [.sortedKeys]),
            let text = String(data: data, encoding: .utf8) else { return "no catalog" }
      return text
    default: return "usage: settings open [pane]|search <text>|choose <n>|key <k>|asapp on|off|close|return|link|press|snap|catalog"
    }
    return "ok"
  }

  // MARK: JumpCloud relay

  /// `jumpcloud setup`: Settings' Set Up… (Ray's Chrome stand-in on the Web Store page). `jumpcloud verify <app>`:
  /// whether that app passes the signature check Ray makes before it starts Google Chrome (`valid` / `invalid`).
  /// `jumpcloud fullscreen on|off`: the relay treats Ray's window as full screen. `jumpcloud opensetting`: the off note's button. `jumpcloud showchrome`: the
  /// fallback note's button (Chrome's window to the front).
  private static func jumpCloud(_ argument: String) -> String {
    let words = argument.split(separator: " ", maxSplits: 1).map(String.init)
    switch words.first {
    case "setup":
      JumpCloudRelay.shared.setUp()
      return "ok"
    case "verify":
      guard words.count == 2 else { return "usage: jumpcloud verify <app>" }
      return RelayChromeApp.isGoogleChrome(URL(fileURLWithPath: words[1])) ? "valid" : "invalid"
    case "fullscreen":
      guard words.count == 2, ["on", "off"].contains(words[1]) else { return "usage: jumpcloud fullscreen on|off" }
      JumpCloudRelay.shared.simulatesFullScreen = words[1] == "on"
      return "ok"
    case "showchrome":
      JumpCloudRelay.shared.showChrome()
      return "ok"
    case "opensetting":
      // The "JumpCloud Go works in Ray" note's button.
      JumpCloudRelay.shared.openSetting()
      return "ok"
    default: return "usage: jumpcloud setup|verify <app>|fullscreen on|off|showchrome|opensetting"
    }
  }

  // MARK: Mouse

  /// `press x y`, `move x y`, `release x y`: one mouse drag in steps, so checks can look at it mid-way.
  private static func mouse(_ type: NSEvent.EventType, _ argument: String, in window: NSWindow?) -> String {
    let numbers = argument.split(separator: " ").compactMap { Double($0) }
    guard let window, let content = window.contentView, numbers.count == 2 || numbers.count == 3 else {
      return "usage: press|move|release x y [clickCount] [opt]"
    }
    // `opt`: ⌥ held (an ⌥-drag's release duplicates).
    let flags: NSEvent.ModifierFlags = argument.split(separator: " ").contains("opt") ? .option : []
    guard let event = NSEvent.mouseEvent(
      with: type, location: NSPoint(x: numbers[0], y: content.bounds.height - numbers[1]), modifierFlags: flags,
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
      eventNumber: 0, clickCount: numbers.count == 3 ? Int(numbers[2]) : 1, pressure: 1) else { return "no event" }
    NSApp.sendEvent(event)
    return "ok"
  }

  private static func drag(_ argument: String, in window: NSWindow?) -> String {
    let numbers = argument.split(separator: " ").compactMap { Double($0) }
    guard let window, let content = window.contentView, numbers.count == 4 else { return "usage: drag x y dx dy" }
    let start = NSPoint(x: numbers[0], y: content.bounds.height - numbers[1])
    func post(_ type: NSEvent.EventType, _ point: NSPoint) {
      guard let event = NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
      NSApp.sendEvent(event)
    }
    post(.leftMouseDown, start)
    for step in 1...5 {
      let t = Double(step) / 5
      post(.leftMouseDragged, NSPoint(x: start.x + numbers[2] * t, y: start.y - numbers[3] * t))
    }
    post(.leftMouseUp, NSPoint(x: start.x + numbers[2], y: start.y - numbers[3]))
    return "ok"
  }

  private static func rowAction(_ argument: String) -> String {
    let parts = argument.split(separator: " ").map(String.init)
    let actions: [String: SidebarRowAction] = [
      "pin": .pin, "unpin": .unpin, "favorite": .addToFavorites, "unfavorite": .removeFromFavorites,
      "back": .backToPinned, "close": .close, "unload": .unload, "newfolder": .newFolder,
      "nestfolder": .newNestedFolder, "togglefolder": .toggleFolder, "outfolder": .removeFromFolder,
      "deletefolder": .deleteFolder, "renamefolder": .renameFolder, "rename": .renameFolder,
      "changeicon": .changeIcon, "pinfolder": .pinFolder, "unpinfolder": .unpinFolder,
      "closetabs": .closeFolderTabs, "mute": .toggleMute, "topinned": .moveToPinned, "totoday": .moveToToday,
    ]
    guard parts.count >= 2, let id = UUID(uuidString: parts[1]),
          let controller = AppController.shared.current, let entry = controller.state.entry(id: id) else {
      return "usage: rowaction <action> <id> [folder id]"
    }
    if parts[0] == "infolder", parts.count == 3, let folder = UUID(uuidString: parts[2]) {
      controller.perform(.moveToFolder(folder), on: entry)
    } else if parts[0] == "color", parts.count == 3 {
      controller.perform(.setColor(parts[2] == "none" ? nil : parts[2]), on: entry)
    } else if parts[0] == "pinurl", parts.count == 3 {
      controller.perform(.setPinnedURL(parts[2]), on: entry)
    } else if let action = actions[parts[0]], parts.count == 2 {
      controller.perform(action, on: entry)
    } else {
      return "usage: rowaction <action> <id> [folder id]"
    }
    return "ok"
  }

  /// `iconpicker state|pick <sf:name>|clear|close`: Change Icon's panel, pressed as a click would.
  /// `linkpreview status <url>|clear|pointer <x> <y>|hide`: the engine's status text for the active tab (as a hovered
  /// link sends it), the pointer at a point in the window's content (bottom-left origin), or gone at once.
  private static func linkPreview(_ argument: String) -> String {
    guard let controller = AppController.shared.current, let tab = controller.activeTab else { return "no tab" }
    let parts = argument.split(separator: " ", maxSplits: 1).map(String.init)
    switch parts.first {
    case "status" where parts.count == 2: controller.tab(tab, didChangeStatusText: parts[1])
    case "clear": controller.tab(tab, didChangeStatusText: "")
    case "pointer" where parts.count == 2:
      let xy = parts[1].split(separator: " ").compactMap { Double($0) }
      guard xy.count == 2 else { return "usage: linkpreview pointer <x> <y>" }
      controller.linkPreview.pointerMoved(to: NSPoint(x: xy[0], y: xy[1]))
    case "hide": controller.linkPreview.hide()
    default: return "usage: linkpreview status <url>|clear|pointer <x> <y>|hide"
    }
    controller.logState("linkPreview")
    return "ok"
  }

  /// `swipe start back|forward | progress <0…1> [finished] | navigate | dismiss`: Chrome's own swipe overlay on the
  /// active tab, driven as its swiper would; `swipe reducemotion on|off|system`.
  private static func swipe(_ argument: String) -> String {
    #if RAY_TEST_HOOKS
    guard let controller = AppController.shared.current else { return "no window" }
    let parts = argument.split(separator: " ").map(String.init)
    if parts.first == "reducemotion", parts.count == 2 {
      SwipeIndicator.reduceMotionOverride = parts[1] == "system" ? nil : parts[1] == "on"
      return "ok"
    }
    let result = ChromeSwipeHook.drive(parts, page: controller.activePageView)
    controller.logState("swipeIndicator")
    return result
    #else
    return "test builds only"
    #endif
  }

  /// `navhistory open|press back|forward toolbar|sidebar [click|hold|drag|right|control|command|middle]`, `navhistory pick <n> [cmd]`,
  /// `navhistory key up|down|return`: back's and forward's history lists.
  private static func navHistory(_ argument: String) -> String {
    let usage = "usage: navhistory open|press back|forward toolbar|sidebar [how] | pick <n> [cmd] | key up|down|return"
    guard let controller = AppController.shared.current else { return "no window" }
    let parts = argument.split(separator: " ").map(String.init)
    switch parts.first {
    case "open" where parts.count == 3, "press" where parts.count == 4:
      guard ["back", "forward"].contains(parts[1]), ["toolbar", "sidebar"].contains(parts[2]) else { return usage }
      let forward = parts[1] == "forward", inSidebar = parts[2] == "sidebar"
      let done = parts[0] == "open" ? controller.openHistoryList(forward: forward, inSidebar: inSidebar)
        : controller.pressHistoryButton(forward: forward, inSidebar: inSidebar, how: parts[3])
      controller.logState("historyList")
      return done ? "ok" : "nothing to list"
    case "pick" where parts.count >= 2:
      guard let index = Int(parts[1]) else { return usage }
      return controller.historyListAction("pick", index: index, newTab: parts.count == 3 && parts[2] == "cmd") ? "ok" : "no list"
    case "key" where parts.count == 2:
      return controller.historyListAction(parts[1]) ? "ok" : "no list"
    default:
      return usage
    }
  }

  private static func iconPicker(_ argument: String) -> String {
    guard let picker = AppController.shared.current?.iconPicker else { return "no picker" }
    let parts = argument.split(separator: " ", maxSplits: 1).map(String.init)
    switch parts.first {
    case "pick" where parts.count == 2: picker.pick(parts[1])
    case "clear": picker.pick(nil)
    case "close": picker.close()
    default: return "usage: iconpicker pick <sf:name>|clear|close"
    }
    return "ok"
  }

  /// `extprompt fake <name>` shows an install prompt as the engine would; `extprompt accept|cancel` clicks it.
  private static func extensionPrompt(_ argument: String) -> String {
    guard let controller = AppController.shared.current else { return "no window" }
    let parts = argument.split(separator: " ", maxSplits: 1).map(String.init)
    switch parts.first {
    case "fake":
      controller.extensions.showInstallPrompt([
        "requestId": "test-install", "id": "abcdefghijklmnopabcdefghijklmnop", "name": parts.count > 1 ? parts[1] : "Test",
        "version": "1.0", "permissions": ["Read and change all your data on all websites"],
      ], in: controller)
      return "ok"
    case "accept": return controller.extensions.answerPrompt(accept: true) ? "ok" : "not ready"
    case "cancel": return controller.extensions.answerPrompt(accept: false) ? "ok" : "no prompt"
    default: return "usage: extprompt fake <name> | accept | cancel"
    }
  }

  /// `onboarding show|next|back|…|snap <path>`: the onboarding overlay, pressed as a click would.
  private static func onboarding(_ argument: String) -> String {
    guard let controller = AppController.shared.current else { return "no window" }
    let words = argument.split(separator: " ", maxSplits: 1).map(String.init)
    switch words.first {
    case "show":
      controller.showOnboarding(.firstRun)
      return "ok"
    case "snap":
      guard words.count == 2 else { return "usage: onboarding snap <path>" }
      return controller.snapshotOnboarding(to: words[1]) ? "ok" : "no onboarding"
    default:
      guard let view = controller.onboarding else { return "no onboarding" }
      return view.command(argument.split(separator: " ").map(String.init))
    }
  }

  /// `rename <id> [title…]`: what the inline editor commits, for a folder or a tab (no title: a tab's page title).
  private static func rename(_ argument: String) -> String {
    let parts = argument.split(separator: " ", maxSplits: 1).map(String.init)
    guard !parts.isEmpty, let id = UUID(uuidString: parts[0]), let controller = AppController.shared.current,
          let entry = controller.state.entry(id: id) else { return "usage: rename <id> [title]" }
    controller.renameEntry(entry, to: parts.count == 2 ? parts[1] : "")
    return "ok"
  }

  /// `rowmenu <id>`: the titles of that row's context menu, as JSON; `rowmenu <id> press <title>` chooses an item
  /// as a click would ("Move to > Today" for a submenu's).
  private static func rowMenu(_ argument: String) -> String {
    let parts = argument.components(separatedBy: " press ")
    guard let id = UUID(uuidString: parts[0]), parts.count <= 2, let controller = AppController.shared.current,
          let entry = controller.state.entry(id: id) else { return "usage: rowmenu <id> [press <title>]" }
    if parts.count == 2 { return controller.pressMenuItem(parts[1], for: entry) ? "ok" : "no item" }
    return json(controller.menuTitles(for: entry))
  }

  private static var importSession: ImportSession?

  /// `crxdrop <absolute path>`: drops that file on the active tab's page as Finder would (the engine's
  /// `ac_extension_drop.mm` installs a .crx through the normal install prompt).
  private static func dropFiles(_ path: String) -> String {
    guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else { return "usage: crxdrop <absolute path>" }
    guard let controller = AppController.shared.current, let tab = controller.activeTab else { return "no tab" }
    let window = controller.window
    func target(in view: NSView) -> NSView? {
      if NSStringFromClass(type(of: view)) == "WebContentsViewCocoa" { return view }
      return view.subviews.lazy.compactMap(target(in:)).first
    }
    guard let view = target(in: tab.view) ?? tab.view.superview.flatMap(target(in:)) else { return "no page view" }
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("ray-test-drop-\(UUID().uuidString)"))
    pasteboard.clearContents()
    pasteboard.writeObjects([URL(fileURLWithPath: path) as NSURL])
    let bounds = view.convert(view.bounds, to: nil)
    let drop = TestDrop(pasteboard: pasteboard, window: window, at: NSPoint(x: bounds.midX, y: bounds.midY))
    let destination = view as AnyObject
    _ = destination.draggingEntered?(drop)
    _ = destination.draggingUpdated?(drop)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
      let accepted = destination.performDragOperation?(drop) ?? false
      destination.concludeDragOperation?(drop)
      respond("crxdrop dropped", accepted ? "accepted" : "refused")
      pasteboard.releaseGlobally()
    }
    return "ok"
  }

  private static func respond(_ line: String, _ result: String) {
    TestEnvironment.writeError("[ray-test] \(line) -> \(result)\n")
  }

  /// The command's answer as JSON text; "null" when the value isn't JSON (a top-level null or string).
  private static func json(_ value: Any) -> String { SettingsPages.json(value, invalid: "null") }

  /// `import <browserId> <profileId> <item,item,…>`: ImportSession.run into the current window. The profile id may
  /// have spaces ("Profile 1").
  private static func runImport(_ argument: String) -> String {
    let words = argument.split(separator: " ").map(String.init)
    let usage = "usage: import <browserId> <profileId> <\(ImportItem.allCases.map(\.rawValue).joined(separator: ","))>"
    guard words.count >= 3, let controller = AppController.shared.current else { return usage }
    let names = words[words.count - 1].split(separator: ",").map(String.init)
    let items = Set(names.compactMap(ImportItem.init(rawValue:)))
    guard items.count == names.count else { return usage }
    let profileId = words[1..<(words.count - 1)].joined(separator: " ")
    guard let source = ImportSession.sources().first(where: { $0.id == words[0] }) else { return "no source" }
    guard let profile = source.profiles.first(where: { $0.id == profileId }) else { return "no profile" }
    let session = importSession ?? ImportSession()
    importSession = session
    session.run(source, profile: profile, items: items, into: controller, event: { _ in }, completion: { _ in })
    return "ok"
  }

  /// `importcheck sources | preview <browserId> <profileId> | passwords | history <url> | bookmarks`: what the
  /// import sees and what landed in the engine, answered on this command's own result line (no passwords in it).
  private static func importCheck(_ line: String, _ argument: String) -> String? {
    let words = argument.split(separator: " ", maxSplits: 1).map(String.init)
    guard let profile = AppController.shared.current?.profile else { return "no window" }
    switch words.first {
    case "sources":
      return json(ImportSession.sources().map { source -> [String: Any] in
        ["id": source.id, "name": source.name, "recommended": source.recommended, "note": source.note ?? NSNull(),
         "icon": source.icon != nil, "profiles": source.profiles.map(\.id),
         "items": ImportItem.allCases.filter(source.items.contains).map(\.rawValue)]
      })
    case "preview":
      let parts = words.count == 2 ? words[1].split(separator: " ", maxSplits: 1).map(String.init) : []
      guard parts.count == 2, let source = ImportSession.sources().first(where: { $0.id == parts[0] }),
            let chosen = source.profiles.first(where: { $0.id == parts[1] }) else { return "usage: importcheck preview <browserId> <profileId>" }
      ImportSession().preview(source, profile: chosen) { preview in
        respond(line, json(["summary": preview.summary,
                            "counts": Dictionary(uniqueKeysWithValues: preview.counts.map { ($0.key.rawValue, $0.value) })]))
      }
      return nil
    case "passwords":
      EngineCalls.call("ac_passwords_list", profile: profile) { reply in
        respond(line, json(reply?["passwords"] ?? reply?["error"] ?? NSNull()))
      }
      return nil
    case "oldvisit":
      // `importcheck oldvisit <url> <days>`: one visit that many days ago, as an import writes it.
      let words = argument.split(separator: " ").map(String.init)
      guard words.count == 3, let days = Double(words[2]), let url = URL(string: words[1]), url.scheme?.hasPrefix("http") == true,
            let body = try? JSONSerialization.data(withJSONObject: ["rows": [["u": words[1], "t": "Old visit", "n": 1,
              "l": Int((Date().timeIntervalSince1970 - days * 86_400) * 1000)]]]) else { return "usage: importcheck oldvisit <url> <days>" }
      EngineCalls.call("ac_history_import", profile: profile, json: body) { reply in respond(line, json(reply ?? NSNull())) }
      return nil
    case "history":
      guard words.count == 2 else { return "usage: importcheck history <url>" }
      EngineCalls.call("ac_history_query", profile: profile, args: ["maxUrls": 100_000, "maxVisits": 1]) { reply in
        let urls = (reply?["entries"] as? [[String: Any]] ?? []).compactMap { $0["u"] as? String }
        respond(line, json(["count": urls.count, "has": urls.contains(words[1])]))
      }
      return nil
    case "bookmarks":
      EngineCalls.call("ac_bookmarks_tree", profile: profile) { reply in respond(line, json(reply ?? NSNull())) }
      return nil
    default:
      return "usage: importcheck sources|preview|passwords|history|bookmarks"
    }
  }

  /// `share permission on|off` (the fake Screen Recording permission), `share fakebar` (a window shaped as Chrome's
  /// share bar, then a scan for it), `share mark <entry id>` (a click on a row's share mark), `share stop` (the active
  /// tab's share, as the note's Stop), and the open picker's `SharePicker.test` commands.
  private static func share(_ argument: String) -> String {
    let words = argument.split(separator: " ").map(String.init)
    guard let controller = AppController.shared.current else { return "no window" }
    switch words.first {
    #if RAY_TEST_HOOKS
    case "permission" where words.count == 2:
      ShareSources.testPermission = words[1] == "on"
      return "ok"
    case "fakebar":
      return ChromeShareBar.testFake() ? "ok" : "not hidden"
    case "windowsnap" where words.count == 2:
      return ShareSnapshot.draw(controller.window.contentView!, to: words[1]) ? "ok" : "no picture"
    #endif
    case "mark" where words.count == 2:
      guard let id = UUID(uuidString: words[1]), controller.pressShareMark(of: id) else { return "no share mark" }
      return "ok"
    case "stop":
      guard let tab = controller.activeTab, ScreenShares.shared.stopSharing(tab) else { return "no share" }
      return "ok"
    default:
      return controller.sharePicker.test(argument)
    }
  }

  private static func run(_ line: String) {
    let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
    guard let command = parts.first else { return }
    let argument = parts.count > 1 ? parts[1] : ""
    HangWatch.lastCommand = String(line.prefix(80))
    let window = AppController.shared.current?.window
    let editor = window?.firstResponder as? NSTextView
    var result = "ok"
    switch command {
    case "reset":
      // Between checks: whatever a check left open closes, so the next one starts from a quiet window.
      for controller in AppController.shared.windows {
        controller.closeCommandBar(focus: false)
        controller.closeFind()
        controller.closeSiteControls()
        controller.closeLibrary()
        controller.panels.close()
        controller.notes.dismiss(overlapping: .infinite)
        controller.endPeek(animated: false)
        controller.sidebar.endInteractionsForSpaceSwitch()
        controller.tabSwitcher.cancel("reset")
        if let sheet = controller.window.attachedSheet { controller.window.endSheet(sheet, returnCode: .cancel) }
        if controller.state.sidebarHidden { controller.toggleSidebar() }
      }
      SettingsWindowController.shared.close()
      SettingsWindowController.shared.forgetLastPane()
      // `reset <n>`: Today keeps its first n tabs (and the start page and the tab on screen), so a long run's
      // leftovers never push rows out of the sidebar's view.
      if let keep = Int(argument), let controller = AppController.shared.current {
        let start = TestEnvironment["RAY_START_URL"] ?? ""
        let tabs = controller.state.today.filter { !$0.isFolder }
        for entry in tabs.dropFirst(keep) where entry.id != controller.state.activeEntryID && entry.currentURL != start {
          if entry.isLive { controller.closeByUser(entry) } else { controller.state.remove(entry) }
        }
        controller.changed("reset")
      }
    case "hangs" where argument == "reset":
      HangWatch.reset()
    case "menu":
      // History's Reopen Closed Tab and Recently Closed answer from their own target.
      let action = Selector(argument + ":")
      // A name nothing answers is a failed command, not an unrecognized-selector exception that ends the app.
      let target: AnyObject? = [ClosedTabsMenu.shared, AppController.shared].first { $0.responds(to: action) }
      if target == nil || !NSApp.sendAction(action, to: target, from: nil) { result = "no action" }
    case "type":
      if let editor { editor.insertText(argument, replacementRange: editor.selectedRange()) } else { result = "no editor" }
    case "enter" where argument == "cmd":
      // ⌘↩ in the command bar.
      if AppController.shared.current?.commandBarReturn(command: true) != true { result = "no command bar" }
    case "enter":
      if let editor { editor.doCommand(by: #selector(NSResponder.insertNewline(_:))) } else { result = "no editor" }
    case "escape":
      if let editor { editor.doCommand(by: #selector(NSResponder.cancelOperation(_:))) } else { result = "no editor" }
    case "down":
      if let editor { editor.doCommand(by: #selector(NSResponder.moveDown(_:))) } else { result = "no editor" }
    case "up":
      if let editor { editor.doCommand(by: #selector(NSResponder.moveUp(_:))) } else { result = "no editor" }
    case "tab":
      if let editor { editor.doCommand(by: #selector(NSResponder.insertTab(_:))) } else { result = "no editor" }
    case "backspace":
      if let editor { editor.doCommand(by: #selector(NSResponder.deleteBackward(_:))) } else { result = "no editor" }
    case "row":
      if let id = UUID(uuidString: argument), AppController.shared.current?.selectEntry(id: id) == true {} else {
        result = "no entry"
      }
    case "rowaction":
      result = rowAction(argument)
    case "rename":
      result = rename(argument)
    case "sidebarundo":
      // `sidebarundo clear`: forgets the current window's sidebar edits (checks start from none).
      guard argument == "clear", let controller = AppController.shared.current else { result = "usage: sidebarundo clear"; break }
      controller.sidebarUndo.clear()
    case "rowmenu":
      result = rowMenu(argument)
    case "selaction":
      // `selaction newfolder`: the selection menu's New Folder with N Tabs.
      if let controller = AppController.shared.current, controller.selectedEntries.count > 1, argument == "newfolder" {
        controller.performOnSelection(.newFolder)
      } else {
        result = "usage: selaction newfolder (two or more selected)"
      }
    case "rowclick":
      // `rowclick <id> cmd|shift|cmdshift|plain`: a click on a row with those keys held, as the sidebar takes one.
      let parts = argument.split(separator: " ").map(String.init)
      if parts.count == 2, let id = UUID(uuidString: parts[0]), let controller = AppController.shared.current,
         let entry = controller.state.entry(id: id) {
        var flags: NSEvent.ModifierFlags = []
        if parts[1].contains("cmd") { flags.insert(.command) }
        if parts[1].contains("shift") { flags.insert(.shift) }
        if !controller.clickRow(entry, flags: flags) { result = "not a row" }
      } else {
        result = "usage: rowclick <id> cmd|shift|cmdshift|plain"
      }
    case "popup":
      // `popup opentab|close`: the newest pop-up window's Open as Tab, or its close (⌘W).
      guard let popup = PopupWindow.all.last else { result = "no pop-up window"; break }
      switch argument {
      case "opentab": popup.pressOpenAsTab()
      case "close": popup.close()
      case let snap where snap.hasPrefix("snap "):
        if !popup.snapshot(to: String(snap.dropFirst(5))) { result = "no picture" }
      default: result = "usage: popup opentab|close|snap <path>"
      }
    case "littleray":
      // `littleray open <url>|openinray|close|closelight|escape|copy|snap <path>|size <w> <h>|reset`: the newest Little
      // Ray's controls (test windows are never key, so these act on it directly), or one opened as a link would be.
      let parts = argument.split(separator: " ", maxSplits: 1).map(String.init)
      if parts.first == "open", parts.count == 2 {
        if LittleRay.open(parts[1]) == nil { result = "no engine" }
        break
      }
      if parts.first == "reset" {
        // Forget the remembered size (back to 900×640).
        RaySettings.shared.rememberLittleRaySize(LittleRay.defaultSize)
        break
      }
      guard let little = LittleRay.all.last else { result = "no little ray"; break }
      switch parts.first ?? "" {
      case "openinray": little.openInRay()
      case "openinspace":
        // `littleray openinspace <n>`: Open in ‹Space› for the normal window's nth Space.
        guard parts.count == 2, let n = Int(parts[1]), let window = AppController.shared.windows.first(where: { !$0.isPrivate }),
              window.state.spaces.indices.contains(n - 1) else { result = "usage: littleray openinspace <n>"; break }
        little.openInRay(space: window.state.spaces[n - 1].id)
      case "close": little.close()
      case "closelight": little.pressCloseLight()
      case "copy": little.copyLink()
      case "escape":
        let escape = NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: little.window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
          isARepeat: false, keyCode: 53)
        if let escape { _ = little.pageDidNotUse(escape) } else { result = "no event" }
      case "snap": if parts.count < 2 || !little.snapshot(to: parts[1]) { result = "no picture" }
      case "size":
        let numbers = (parts.count == 2 ? parts[1] : "").split(separator: " ").compactMap { Double($0) }
        guard numbers.count == 2 else { result = "usage: littleray size <w> <h>"; break }
        little.resize(to: NSSize(width: numbers[0], height: numbers[1]))
      default: result = "usage: littleray open <url>|openinray|close|closelight|escape|copy|snap <path>|size <w> <h>|reset"
      }
    case "colorpad":
      // `colorpad hue <0-1>|pick <s> <b>|close`.
      let parts = argument.split(separator: " ").map(String.init)
      let numbers = parts.dropFirst().compactMap(Double.init).map { CGFloat($0) }
      guard parts.first == "close" || ColorPadPopup.pad != nil else { result = "no pad"; break }
      switch parts.first {
      case "close": ColorPadPopup.close()
      case "hue" where numbers.count == 1: ColorPadPopup.pad?.set(hue: numbers[0])
      case "pick" where numbers.count == 2: ColorPadPopup.pad?.set(saturation: numbers[0], brightness: numbers[1])
      default: result = "usage: colorpad hue <h>|pick <s> <b>|close"
      }
      if result == "ok", let data = try? JSONSerialization.data(withJSONObject: ColorPadPopup.debug),
         let text = String(data: data, encoding: .utf8) { result = text }
    case "library":
      // `library toggle|tab downloads|bookmarks`.
      let parts = argument.split(separator: " ").map(String.init)
      guard let controller = AppController.shared.current else { result = "no window"; break }
      switch parts.first {
      case "toggle": controller.toggleLibrary()
      case "tab":
        guard parts.count == 2, let tab = LibrarySheetView.Tab(rawValue: parts[1]), controller.chooseLibraryTab(tab)
        else { result = "no library"; break }
      default: result = "usage: library toggle|tab downloads|bookmarks"
      }
    case "space":
      // `space switch <n>|click <n>|next|previous|new|delete|deletenow|swipe <dx> [steps] [hold]|editor …|question
      // cancel|delete|move <entry> <n>|state`.
      guard let controller = AppController.shared.current else { result = "no window"; break }
      result = controller.spaceCommand(argument.split(separator: " ").map(String.init))
    case "sidebarlist":
      // `sidebarlist scroll <y>` (a user's scroll), `sidebarlist doubleclick` (a double click on empty space).
      let parts = argument.split(separator: " ").map(String.init)
      guard let controller = AppController.shared.current else { result = "no window"; break }
      if parts.count == 2, parts[0] == "scroll", let y = Double(parts[1]) {
        controller.scrollSidebarList(to: y)
      } else if parts == ["doubleclick"] {
        if !controller.doubleClickSidebarSpace() { result = "no sidebar" }
      } else if parts == ["dragedge"] {
        // `sidebarlist dragedge`: a drag from elsewhere reaching the hidden sidebar's edge.
        controller.dragReachedEdge()
      } else if parts.count == 3, parts[0] == "dragto", let x = Double(parts[1]), let y = Double(parts[2]) {
        // `sidebarlist dragto <x> <y>`: the view AppKit gives a drag at that window point (top left).
        result = controller.dragDestination(at: NSPoint(x: x, y: y))
      } else if parts.count >= 5, parts[0] == "drop", let x = Double(parts[1]), let y = Double(parts[2]) {
        // `sidebarlist drop <x> <y> link|text|file <value…>`: a drop from elsewhere at that window point (top left).
        let value = parts[4...].joined(separator: " ")
        let item: SidebarDroppedItem? = switch parts[3] {
        case "link": .link(value)
        case "text": .text(value)
        case "file": .file(URL(fileURLWithPath: value))
        default: nil
        }
        if let item, controller.dropOnSidebar([item], at: NSPoint(x: x, y: y)) {} else { result = "nothing dropped" }
      } else {
        result = "usage: sidebarlist scroll <y>|doubleclick|dragedge|dragto <x> <y>|drop <x> <y> link|text|file <value>"
      }
    case "iconpicker":
      result = iconPicker(argument)
    case "soundclick":
      // `soundclick <id>`: a click on the sound mark of that entry's row.
      if let id = UUID(uuidString: argument), AppController.shared.current?.pressSound(of: id) == true {} else {
        result = "no sound mark"
      }
    case "closeclick":
      // `closeclick <id>`: a click on that row's close button (− or ×); answers the mark it pressed.
      if let id = UUID(uuidString: argument), let mark = AppController.shared.current?.pressClose(of: id) { result = mark } else {
        result = "no close button"
      }
    case "sight":
      // `sight hidden|visible|off`: the current window as the user would see it (covered, on another Space) or not,
      // or back to what macOS says.
      if ["hidden", "visible", "off"].contains(argument), let controller = AppController.shared.current {
        controller.fakeWindowSight(argument == "off" ? nil : argument == "visible")
      } else {
        result = "usage: sight hidden|visible|off"
      }
    case "share":
      result = share(argument)
    case "linkpreview":
      result = linkPreview(argument)
    case "swipe":
      result = swipe(argument)
    case "sidebarwidth":
      // `sidebarwidth <n>|drag <dx> [hold]|release|double|sweep <dx> <frames>`: the sidebar's edge.
      #if RAY_TEST_HOOKS
      result = AppController.shared.current?.testResize(argument) ?? "no window"
      #else
      result = "test builds only"
      #endif
    case "navhistory":
      result = navHistory(argument)
    case "extinstall":
      AppController.shared.current?.extensions.installUnpacked(argument) { id in
        TestEnvironment.writeError("[ray-test] installed \(id ?? "nothing")\n")
      }
    case "extrun":
      if let controller = AppController.shared.current, let tab = controller.activeTab {
        controller.extensions.run(argument, on: tab, anchor: controller.extensionsAnchor)
      } else {
        result = "no tab"
      }
    case "extprompt":
      result = extensionPrompt(argument)
    case "extclose":
      AppController.shared.current?.extensions.closePopup()
    case "crxdrop":
      result = dropFiles(argument)
    case "extfailed":
      guard let engine = RayCoreEngine.shared else { result = "no engine"; break }
      AppController.shared.engine(engine, extensionInstallFailed: argument, tab: AppController.shared.current?.activeTab)
    case "memorysaver":
      // Answered later, on the engine's reply: Memory Saver's state as the engine has it.
      guard let profile = AppController.shared.current?.profile else { result = "no window"; break }
      EngineCalls.call("ac_memory_saver", profile: profile) { reply in respond(line, json(reply ?? NSNull())) }
      return
    case "onboarding":
      result = onboarding(argument)
    case "winsize":
      // `winsize <width> <height>`: the current window's content size (the window's minimum still holds).
      let size = argument.split(separator: " ").compactMap { Double($0) }
      if size.count == 2, let window { window.setContentSize(NSSize(width: size[0], height: size[1])) } else {
        result = "usage: winsize <width> <height>"
      }
    case "arcimport":
      if AppController.shared.current?.answerArcImport(argument == "accept") != true { result = "no prompt" }
    case "import":
      result = runImport(argument)
    case "importcheck":
      // Answered later, on the engine's reply.
      guard let answer = importCheck(line, argument) else { return }
      result = answer
    case "closed":
      // `closed <n>`: History › Recently Closed's n-th item (0 is the newest), clicked.
      if !ClosedTabsMenu.shared.pressRecentlyClosed(Int(argument) ?? -1) { result = "no item" }
    case "historydelete":
      // `historydelete <url>`: that page out of history, as History's own Remove does.
      if let profile = AppController.shared.current?.profile {
        EngineCalls.call("ac_history_delete_urls", profile: profile, args: ["urls": [argument]]) { _ in }
      } else {
        result = "no window"
      }
    case "windows":
      // How many browser windows are open (a closed one is gone once its close has finished).
      result = "\(AppController.shared.windows.count)"
    case "closewindow":
      // A sheet left open (Save Page As from an earlier check's ⌘S) keeps a window from closing: cancel it first, as
      // you would before closing the window.
      // `closewindow private`: the private window, whichever window is current.
      let target = argument == "private"
        ? AppController.shared.windows.first(where: { $0.isPrivate }) : AppController.shared.current
      if let window = target?.window {
        if let sheet = window.attachedSheet {
          window.endSheet(sheet, returnCode: .cancel)
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { window.performClose(nil) }
        } else {
          window.performClose(nil)
        }
      }
    case "reopen":
      _ = AppController.shared.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
    case "appopen":
      result = openFromOtherApp(argument)
    case "bookmarks":
      // Answered later when it waits for the engine (add, folder, tree).
      guard let answer = bookmarks(line, argument) else { return }
      result = answer
    case "pwprompt":
      result = AppController.shared.current?.passwords.test(argument) ?? "no window"
    case "afprompt":
      result = AppController.shared.current?.autofill.test(argument) ?? "no window"
    case "perm":
      if AppController.shared.current?.permissions.press(argument) != true { result = "not ready" }
    case "aboutsnap":
      AppController.shared.showAbout(nil)
      result = "no panel"
      if let panel = NSApp.windows.first(where: { $0.isVisible && $0 is NSPanel }), let view = panel.contentView {
        if view.writePNG(to: argument) { result = "ok" }
        panel.close()
      }
    case "site":
      if AppController.shared.current?.siteControlsCommand(argument.split(separator: " ").map(String.init)) != true {
        result = "no panel"
      }
    case "sitesnap":
      if AppController.shared.current?.snapshotSiteControls(to: argument) != true { result = "no panel" }
    case "toolbarfit":
      // toolbarfit <url>: shows that address in the page bar's field; answers "fits" or "clipped".
      guard let fits = AppController.shared.current?.toolbarAddressFits(argument) else { result = "no toolbar"; break }
      result = fits ? "fits" : "clipped"
    case "toolbarsnap":
      if AppController.shared.current?.snapshotToolbar(to: argument) != true { result = "no toolbar" }
    case "sidebarsnap":
      if AppController.shared.current?.snapshotSidebar(to: argument) != true { result = "no sidebar" }
    case "barsnap":
      if AppController.shared.current?.snapshotCommandBar(to: argument) != true { result = "no command bar" }
    case "fieldburst":
      // fieldburst <count> <ms> <folder>: the address field, every <ms>, while a page loads.
      let parts = argument.split(separator: " ", maxSplits: 2).map(String.init)
      if parts.count != 3 || AppController.shared.current?.snapshotAddressBurst(
        to: parts[2], count: Int(parts[0]) ?? 0, interval: (Double(parts[1]) ?? 0) / 1000) != true { result = "no toolbar" }
    case "toolbarreload":
      // The toolbar's reload button, which is a stop button while the page loads.
      AppController.shared.current?.pressToolbarReload()
    case "dlsnap":
      if AppController.shared.current?.snapshotDownloads(to: argument) != true { result = "no list" }
    case "dlopen":
      AppController.shared.current?.showDownloads()
    case "dlhold":
      // A fake held download (test builds), so the list's Keep and Discard show.
      AppController.shared.current?.downloads.debugHold(argument)
    case "dl":
      let parts = argument.split(separator: " ").map(String.init)
      if parts.count == 2, ["keep", "discard"].contains(parts[0]), let controller = AppController.shared.current {
        if !controller.pressDownload(parts[1], keep: parts[0] == "keep") { result = "not ready" }
      } else {
        result = "usage: dl keep|discard <id>"
      }
    case "hover":
      let numbers = argument.split(separator: " ").compactMap { Double($0) }
      if numbers.count == 2 { AppController.shared.current?.hoverSidebar(at: NSPoint(x: numbers[0], y: numbers[1])) } else {
        result = "usage: hover x y"
      }
    case "pixelscale":
      // Lay the sidebar out as on a display of this scale ("off": the window's own).
      PixelGrid.scaleOverride = argument == "off" ? nil : Double(argument).map { CGFloat($0) }
      func relayout(_ view: NSView) {
        view.needsLayout = true
        view.subviews.forEach(relayout)
      }
      for window in NSApp.windows { window.contentView.map(relayout) }
    case "renamedone":
      if AppController.shared.current?.pressRenameDone() != true { result = "not renaming" }
    case "pointer":
      let numbers = argument.split(separator: " ").compactMap { Double($0) }
      if numbers.count == 2 {
        AppController.shared.current?.pointer(at: NSPoint(x: numbers[0], y: numbers[1]), appActive: true)
      } else {
        result = "usage: pointer x y"
      }
    case "peek":
      if argument == "on" { AppController.shared.current?.beginPeek() } else { AppController.shared.current?.endPeek(animated: true) }
    case "terminate":
      NSApp.terminate(nil)
    case "state":
      AppController.shared.current?.logState("probe")
    case "onscreen":
      result = onScreen(argument, window)
    case "hit":
      let numbers = argument.split(separator: " ").compactMap { Double($0) }
      if let window, let frameView = window.contentView?.superview, numbers.count == 2 {
        let point = NSPoint(x: numbers[0], y: frameView.bounds.height - numbers[1])
        var chain: [String] = []
        var view = frameView.hitTest(point)
        while let current = view, chain.count < 6 {
          chain.append(String(describing: type(of: current)))
          view = current.superview
        }
        result = chain.joined(separator: " < ")
      }
    case "key":
      switch argument {
      case "ctrlup": result = releaseControl(in: window)
      case "ctrltap":
        // ⌃Tab and Control let go at once, as a quick tap (the switcher never shows).
        result = key("tab ctrl keywin", in: window) == "ok" ? releaseControl(in: window) : "no event"
      default: result = key(argument, in: window)
      }
    case "tabswitcher":
      // `tabswitcher hover|click <n>`: the pointer over the switcher's card n, or a click on it.
      let parts = argument.split(separator: " ").map(String.init)
      guard parts.count == 2, let card = Int(parts[1]), let switcher = AppController.shared.current?.tabSwitcher,
            switcher.shown else { result = "usage: tabswitcher hover|click <n> (while it shows)"; break }
      if parts[0] == "hover" { switcher.hover(card, force: true) } else { switcher.click(card) }
    case "setting":
      result = setting(argument)
    case "settings":
      result = settingsWindow(argument)
    case "general":
      // Settings › General's own controls (`general cta|login|ask|…`), else its fakes (`general default yes`, …).
      let words = argument.split(separator: " ", maxSplits: 1).map(String.init)
      let pane = GeneralPaneContent.current?.press(words) ?? "no pane"
      result = pane == "no such control" || pane == "no pane" ? GeneralSystem.shared.command(words) : pane
    case "defaultask":
      result = DefaultBrowserAsk.shared.command(argument)
    case "warning":
      result = CloseWarnings.command(argument)
    case "pagequestion":
      result = AppController.shared.current?.pageQuestions.test(argument) ?? "no window"
    case "crashed":
      result = AppController.shared.current?.crashedPages.test(argument) ?? "no window"
    case "privacy": result = PrivacyPaneContent.test(argument)
    case "spacespane": result = SpacesPaneContent.test(argument)
    case "extpane": result = ExtensionsPaneContent.test(argument)
    case "passwords":
      guard let answer = PasswordsPaneContent.shared.test(line, argument) else { return }
      result = answer
    case "autofill":
      guard let answer = AutofillPaneContent.shared.test(line, argument) else { return }
      result = answer
    case "appicon":
      result = AppIconSet.test(argument)
    case "searchpane":
      result = SearchPaneContent.testCommand(argument)
    case "jumpcloud":
      result = jumpCloud(argument)
    case "shortcuts":
      result = ShortcutsPaneContent.testCommand(argument, makeEvent: shortcutKeyEvent)
    case "dialogs":
      // Chrome's tab-modal dialogs are their own windows, beside the browser window. Frames in screen points.
      let browser = window
      let frames = NSApp.windows.filter { $0 !== browser && $0 is NSPanel == false
        && $0.contentView?.subviews.contains { "\(type(of: $0))" == "WebContentsViewCocoa" } == true }
        .map { NSStringFromRect($0.frame) }
      result = "[" + frames.map { "\"\($0)\"" }.joined(separator: ",") + "]"
    case "note":
      // The notes' own test command: show, ask, press, dismiss, hover, progress.
      guard let controller = AppController.shared.current else { result = "no window"; break }
      if let answer = controller.notes.test(argument) { result = answer }
    case "zoom":
      if AppController.shared.current?.zoomCommand(argument) != true { result = "usage: zoom in|out|reset (a page open)" }
    case "drag":
      result = drag(argument, in: window)
    case "press":
      result = mouse(.leftMouseDown, argument, in: window)
    case "move":
      result = mouse(.leftMouseDragged, argument, in: window)
    case "release":
      result = mouse(.leftMouseUp, argument, in: window)
    default:
      result = "unknown"
    }
    TestEnvironment.writeError("[ray-test] \(line) -> \(result)\n")
  }

  // MARK: Bookmarks

  /// `bookmarks state|open|close|toggle|search <text>|key up|down|left|right|return|escape|click <id> [cmd]|menu <id>|
  /// press <id> <title>|rename <id>|renameto <text>|add <parent> <url> [title]|remove <id>|folder <title>|addtab|
  /// alltabs|tree|menubar|
  /// menubarpress <a > b>|openall open|cancel`: the Bookmarks panel's and menu's own controls, and the engine's tree.
  private static func bookmarks(_ line: String, _ argument: String) -> String? {
    let words = argument.split(separator: " ", maxSplits: 1).map(String.init)
    let rest = words.count > 1 ? words[1] : ""
    guard let controller = AppController.shared.current else { return "no window" }
    let store = Bookmarks.shared
    let list = controller.bookmarksList
    switch words.first {
    case "open": controller.showBookmarks()
    case "close": controller.closeBookmarks()
    case "toggle": if !controller.pressBookmarksButton() { return "no button" }
    case "search":
      guard let list else { return "not open" }
      list.debugSearch(rest)
    case "key":
      guard let list else { return "not open" }
      let keys: [String: Selector] = [
        "up": #selector(NSResponder.moveUp(_:)), "down": #selector(NSResponder.moveDown(_:)),
        "left": #selector(NSResponder.moveLeft(_:)), "right": #selector(NSResponder.moveRight(_:)),
        "return": #selector(NSResponder.insertNewline(_:)), "escape": #selector(NSResponder.cancelOperation(_:)),
      ]
      guard let selector = keys[rest] else { return "usage: bookmarks key up|down|left|right|return|escape" }
      list.key(selector)
    case "click":
      let parts = rest.split(separator: " ").map(String.init)
      guard let list, let id = parts.first, let node = list.row(for: id) else { return "no row" }
      list.click(node, modifiers: parts.dropFirst().contains("cmd") ? .command : [])
    case "menu":
      guard let list, let node = list.row(for: rest) else { return "no row" }
      return json(list.menu(for: node).items.map { $0.isSeparatorItem ? "-" : ($0.isEnabled ? "" : "~") + $0.title })
    case "press":
      let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
      guard let list, parts.count == 2, let node = list.row(for: parts[0]) else { return "no row" }
      guard let item = list.menu(for: node).items.first(where: { $0.title == parts[1] }), item.isEnabled,
            let action = item.representedObject as? BookmarkMenuAction else { return "no item" }
      action.run(nil)
    case "rename":
      guard let list, list.row(for: rest) != nil else { return "no row" }
      list.beginRename(rest)
    case "renameto":
      guard let list, list.debugRename(rest) else { return "not renaming" }
    case "add":
      let parts = rest.split(separator: " ", maxSplits: 2).map(String.init)
      guard parts.count >= 2 else { return "usage: bookmarks add <parent> <url> [title]" }
      store.add(url: parts[1], title: parts.count > 2 ? parts[2] : "", in: parts[0]) { id in respond(line, id) }
      return nil
    case "remove":
      _ = store.remove(rest)
    case "folder":
      store.addFolder(rest) { id in respond(line, id) }
      return nil
    case "addtab": controller.bookmarkTab()
    case "tree":
      store.reload {
        func value(_ node: Bookmark) -> [String: Any] {
          var out: [String: Any] = ["id": node.id, "title": node.title]
          if let url = node.url { out["url"] = url } else { out["children"] = node.children.map(value) }
          return out
        }
        respond(line, json(["bar": store.bar.map(value) as Any? ?? NSNull(), "other": store.other.map(value) as Any? ?? NSNull()]))
      }
      return nil
    case "menubar": return json(BookmarksMenu.shared.debugItems())
    case "menubarpress": if !BookmarksMenu.shared.debugPress(rest) { return "no item" }
    case "openall":
      guard let question = controller.openAllQuestion else { return "no question" }
      question.buttons[rest == "open" ? 1 : 0].performClick(nil)
    default:
      return "unknown bookmarks command"
    }
    return "ok"
  }
}

/// A file drag from outside Ray, for `crxdrop`: what AppKit hands a drag destination.
private final class TestDrop: NSObject, NSDraggingInfo {
  let draggingPasteboard: NSPasteboard
  let draggingDestinationWindow: NSWindow?
  let draggingLocation: NSPoint
  init(pasteboard: NSPasteboard, window: NSWindow, at point: NSPoint) {
    draggingPasteboard = pasteboard
    draggingDestinationWindow = window
    draggingLocation = point
  }
  var draggingSourceOperationMask: NSDragOperation { .copy }
  var draggedImageLocation: NSPoint { draggingLocation }
  var draggedImage: NSImage? { nil }
  var draggingSource: Any? { nil }
  var draggingSequenceNumber: Int { 1 }
  var draggingFormation: NSDraggingFormation = .default
  var animatesToDestination = false
  var numberOfValidItemsForDrop = 1
  var springLoadingHighlight: NSSpringLoadingHighlight { .none }
  func slideDraggedImage(to screenPoint: NSPoint) {}
  func resetSpringLoading() {}
  func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?,
                              classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                              using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
