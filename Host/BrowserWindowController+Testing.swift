import AppKit

extension BrowserWindowController {
  // MARK: Test snapshots

  func snapshotSidebar(to path: String) -> Bool {
    for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
      let old = sidebar.appearance
      sidebar.appearance = NSAppearance(named: appearance)
      defer { sidebar.appearance = old }
      sidebar.layoutSubtreeIfNeeded()
      sidebar.displayIfNeeded()
      CATransaction.flush()
      guard let layer = sidebar.layer else { return false }
      let pickerFrame = iconPicker.map { sidebar.convert($0.bounds, from: $0) }
      let size = NSSize(width: max(sidebar.bounds.width, (pickerFrame?.maxX ?? 0) + 8), height: sidebar.bounds.height)
      guard let context = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
      context.scaleBy(x: 2, y: 2)
      sidebar.effectiveAppearance.performAsCurrentDrawingAppearance {
        context.setFillColor(SidebarColors.background.cgColor)
      }
      context.fill(CGRect(origin: .zero, size: size))
      if sidebar.isFlipped {
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
      }
      layer.render(in: context)
      if let picker = iconPicker, let pickerLayer = picker.layer, let pickerFrame {
        picker.appearance = NSAppearance(named: appearance)
        picker.layoutSubtreeIfNeeded()
        picker.displayIfNeeded()
        CATransaction.flush()
        context.saveGState()
        context.translateBy(x: pickerFrame.minX, y: pickerFrame.minY)
        pickerLayer.render(in: context)
        context.restoreGState()
        picker.appearance = nil
      }
      guard let image = context.makeImage(),
            let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
            (try? png.write(to: URL(fileURLWithPath: "\(path)-\(name).png"))) != nil else { return false }
    }
    return true
  }

  func toolbarAddressFits(_ url: String) -> Bool? {
    toolbarShown ? toolbar.addressFits(url) : nil
  }

  func snapshotToolbar(to path: String) -> Bool {
    let view = toolbar
    let old = view.appearance
    view.appearance = NSAppearance(named: .aqua)
    defer { view.appearance = old }
    view.layoutSubtreeIfNeeded()
    return view.writePNG(to: path)
  }

  func snapshotCommandBar(to path: String) -> Bool {
    guard let bar = commandBar else { return false }
    let old = bar.appearance
    bar.appearance = NSAppearance(named: .aqua)
    defer { bar.appearance = old }
    bar.layoutSubtreeIfNeeded()
    bar.displayIfNeeded()
    let rect = bar.panelFrame.insetBy(dx: -16, dy: -16).intersection(bar.bounds)
    guard !rect.isEmpty, let rep = bar.displayedBitmap(in: rect) else { return false }
    let image = NSImage(size: rect.size)
    image.lockFocus()
    NSColor(white: 0.9, alpha: 1).setFill()
    NSRect(origin: .zero, size: rect.size).fill()
    rep.draw(in: NSRect(origin: .zero, size: rect.size))
    image.unlockFocus()
    guard let tiff = image.tiffRepresentation,
          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return false }
    return (try? png.write(to: URL(fileURLWithPath: path))) != nil
  }

  func snapshotAddressBurst(to folder: String, count: Int, interval: TimeInterval) -> Bool {
    guard toolbarShown, count > 0 else { return false }
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let old = toolbar.appearance
    toolbar.appearance = NSAppearance(named: .darkAqua)
    var taken = 0
    Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] timer in
      guard let self else { return timer.invalidate() }
      _ = self.toolbar.snapshotAddress(to: (folder as NSString).appendingPathComponent(String(format: "field-%02d.png", taken)))
      taken += 1
      if taken >= count {
        timer.invalidate()
        self.toolbar.appearance = old
        TestEnvironment.log("field burst done (\(taken))")
      }
    }
    return true
  }

  func snapshotDownloads(to path: String) -> Bool {
    guard let panel = downloadsList else { return false }
    for (name, appearance, view) in [("light", NSAppearance.Name.aqua, panel as NSView), ("dark", .darkAqua, panel),
                                     ("sidebar", .aqua, sidebar)] {
      let old = view.appearance
      view.appearance = NSAppearance(named: appearance)
      view.layoutSubtreeIfNeeded()
      view.displayIfNeeded()
      guard let rep = view.displayedBitmap() else { return false }
      let image = NSImage(size: view.bounds.size)
      image.lockFocus()
      (appearance == .aqua ? NSColor(white: 0.97, alpha: 1) : NSColor(white: 0.17, alpha: 1)).setFill()
      NSRect(origin: .zero, size: view.bounds.size).fill()
      rep.draw(in: NSRect(origin: .zero, size: view.bounds.size))
      image.unlockFocus()
      view.appearance = old
      guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
      else { return false }
      let file = path.replacingOccurrences(of: ".png", with: "-\(name).png")
      guard (try? png.write(to: URL(fileURLWithPath: file))) != nil else { return false }
    }
    return true
  }

  func pressDownload(_ id: String, keep: Bool) -> Bool {
    downloadsList?.row(for: id)?.press(keep: keep) ?? false
  }

  func hoverSidebar(at point: NSPoint) { sidebar.debugHover(at: point) }

  func pressRenameDone() -> Bool { sidebar.debugPressRenameDone() }

  // MARK: Space tests

  private func spacesDebug(_ describe: (SidebarEntry) -> [String: Any]) -> [String: Any] {
    [
      "current": currentSpaceIndex,
      "list": state.spaces.map { space -> [String: Any] in
        ["id": space.id.uuidString, "name": space.name, "icon": space.icon ?? NSNull(), "color": space.color ?? NSNull(),
         "accent": space.accent ?? NSNull(), "profile": space.profile ?? NSNull(),
         "pinned": space.pinned.map(describe), "today": space.today.map(describe),
         "active": space.activeEntryID?.uuidString ?? NSNull()]
      },
      "loadedProfiles": spaceProfiles.keys.sorted(),
      "windowProfile": profile === mainProfile ? NSNull() : profile.name as Any,
      "extensionsFollow": extensions.profile === profile,
      "colorPad": ColorPadPopup.debug,
      "switches": spaceSwitches,
      "header": sidebar.spaceHeaderTitle,
      "dockShown": sidebar.spaceDockShown,
      "slides": sidebar.slideCount, "settledEarly": sidebar.settledEarly, "offSpaceOpens": offSpaceOpens,
      "sliding": sidebar.isSliding,
      "swipeCommits": sidebar.swipeCommits, "swipeCancels": sidebar.swipeCancels,
      "profiles": profilesDebug, "deletedProfiles": deletedProfiles,
      "look": ["window": SpaceLook.windowHex as Any? ?? NSNull(), "accent": ProfileColor.spaceAccentHex as Any? ?? NSNull()],
      "editor": spaceEditor?.debug ?? NSNull(),
      "editorPanel": panels.name ?? NSNull(),
      "mode": state.current.mode ?? NSNull(),
      "strength": state.current.strength ?? NSNull(),
      "windowAppearance": window.appearance?.name.rawValue ?? NSNull(),
      "blankBands": sidebar.lastBlankBands,
      "question": lastSpaceQuestion ?? NSNull(),
    ]
  }

  func spaceCommand(_ words: [String]) -> String {
    let rest = words.dropFirst()
    switch words.first {
    case "switch":
      guard let n = rest.first.flatMap(Int.init) else { return "usage: space switch <n>" }
      switchSpace(number: n)
    case "click":
      guard let n = rest.first.flatMap(Int.init), sidebar.pressSpaceCell(n - 1) else { return "no such space" }
    case "next": cycleSpace(by: 1)
    case "previous": cycleSpace(by: -1)
    case "new": newSpace()
    case "delete": askDeleteSpace(state.current)
    case "deletenow": deleteSpace(state.current)
    case "swipe":
      guard let distance = rest.first.flatMap(Double.init) else { return "usage: space swipe <dx> [steps] [hold]" }
      let steps = rest.dropFirst().first.flatMap(Int.init) ?? 8
      sidebar.debugSwipe(by: CGFloat(distance), steps: steps, release: !rest.contains("hold"))
    case "editor":
      guard let editor = spaceEditor else { return "no editor" }
      switch rest.first {
      case "name": editor.setName(rest.dropFirst().joined(separator: " "))
      case "icon":
        guard let n = rest.dropFirst().first.flatMap(Int.init), editor.choose(iconAt: n) else { return "no icon" }
      case "window": editor.choose(window: rest.dropFirst().first.flatMap(Int.init), accent: nil)
      case "accent": editor.choose(window: nil, accent: rest.dropFirst().first.flatMap(Int.init))
      case "custom":
        guard rest.count == 3, editor.pickCustom(String(rest[rest.startIndex + 1]), hex: String(rest[rest.startIndex + 2]))
        else { return "usage: space editor custom window|accent #RRGGBB" }
      case "profile":
        guard let n = rest.dropFirst().first.flatMap(Int.init), editor.chooseProfile(n) else { return "no profile" }
      case "confirm": editor.confirmButton.onClick?()
      case "iconpicker":
        let arg = Array(rest.dropFirst())
        if arg.isEmpty { editor.iconButton.onClick?() }
        guard let picker = panels.content as? SpaceIconPicker else { return "no picker" }
        if arg.first == "search" { picker.setSearch(arg.dropFirst().joined(separator: " ")) }
        if arg.first == "pick" { guard let n = arg.dropFirst().first.flatMap(Int.init), picker.pick(n) else { return "no item" } }
        if arg.first == "shown" { return picker.shown.prefix(12).joined(separator: " ") }
      case "theme":
        let arg = Array(rest.dropFirst())
        if spaceTheme == nil { editor.themeRow.onClick?() }
        guard let theme = spaceTheme else { return "no theme" }
        if arg.first == "mode", let n = arg.dropFirst().first.flatMap(Int.init) { theme.choose(mode: n) }
        if arg.first == "strength", let v = arg.dropFirst().first.flatMap(Double.init) { theme.setStrength(v) }
        if arg.first == "custom" { theme.openPad(accent: arg.dropFirst().first == "accent") }
      case "newprofile":
        if newProfileCard == nil { openNewProfileCard() }
        guard let card = newProfileCard else { return "no card" }
        let name = rest.dropFirst().joined(separator: " ")
        if !name.isEmpty {
          card.type(name)
          card.create.onClick?()
        }
      case "closepanel": spaceSubPanel?.close()
      default: return "usage: space editor name|icon|window|accent|custom|profile|iconpicker|theme|newprofile|closepanel|confirm"
      }
    case "question":
      guard let question = spaceQuestion else { return "no question" }
      let index = rest.first == "delete" ? 1 : 0
      guard question.buttons.indices.contains(index), question.buttons[index].isEnabled else { return "not ready" }
      question.buttons[index].onClick?()
    case "move":
      guard rest.count == 2, let id = UUID(uuidString: String(rest[rest.startIndex])),
            let n = Int(rest[rest.startIndex + 1]), state.spaces.indices.contains(n - 1),
            let entry = state.entry(id: id) else { return "usage: space move <entry> <n>" }
      perform(.moveToSpace(state.spaces[n - 1].id), on: entry)
    case "state": break
    default:
      return "usage: space switch|click|next|previous|new|delete|deletenow|swipe|editor|question|move|state"
    }
    logState("space")
    return "ok"
  }

  // MARK: State log

  func logState(_ event: String) {
    guard Self.logsState else { return }
    func describe(_ entry: SidebarEntry) -> [String: Any] {
      [
        "id": entry.id.uuidString, "kind": entry.kind.rawValue, "title": entry.displayTitle,
        "customTitle": entry.customTitle ?? NSNull(), "pageTitle": entry.isFolder ? NSNull() : entry.pageTitle,
        "url": entry.currentURL, "pinnedURL": entry.pinnedURL ?? NSNull(), "live": entry.isLive,
        "away": entry.isAwayFromPinned, "tab": entry.isLive ? Int(entry.tab!.tabId) : NSNull(),
        "parent": entry.parentID?.uuidString ?? NSNull(), "open": entry.isOpen ?? NSNull(),
        "color": entry.color ?? NSNull(), "icon": entry.icon ?? NSNull(), "group": entry.groupToken ?? NSNull(),
        "muted": entry.isLive && entry.tab?.muted == true,
        "audible": entry.isLive && entry.tab?.audible == true,
      ]
    }
    var state: [String: Any] = [
      "event": event,
      "active": activeTab.map { Int($0.tabId) } ?? NSNull(),
      "activeEntry": self.state.activeEntryID?.uuidString ?? NSNull(),
      "sharedLinks": lastShared,
      "preconnects": preconnects,
      "address": sidebar.addressText,
      "addressField": sidebar.addressDebug,
      "sidebarAddressShown": sidebar.addressShown,
      "sidebarSiteButton": !sidebar.siteButton.isHidden,
      "pages": pages.debugState,
      "cardFrame": NSStringFromRect(pages.frame),
      "windowFrame": NSStringFromRect(window.frame),
      "windowNumber": window.windowNumber,
      "windowMovable": window.isMovable,
      "windowVisibleOnScreen": window.occlusionState.contains(.visible),
      "windowOnActiveSpace": window.isOnActiveSpace,
      "fullScreen": isFullScreen,
      "toolbar": toolbarShown ? [
        "address": toolbar.addressText, "frame": NSStringFromRect(toolbar.frame), "field": toolbar.addressDebug,
        "navigation": toolbar.showsNavigation, "navigationProgress": toolbar.navigation, "navigationSteps": navigationSteps,
      ] as [String: Any] : NSNull(),
      "private": isPrivate,
      "arcImport": arcImportShown ?? NSNull(),
      "import": importLog ?? NSNull(),
      "permission": permissions.shown ?? NSNull(),
      "passwordPrompt": passwords.state,
      "autofillPrompt": autofill.state,
      "pageQuestion": pageQuestions.state,
      "blockedPopups": popups.state,
      "crashedPage": crashedPages.state,
      "pictureInPicture": ["steps": pictureInPictureSteps, "windowSeen": pages.windowSeen],
      "screenShare": [
        "picker": sharePicker.state, "shares": ScreenShares.shared.state, "window": shareIndicators.state,
      ] as [String: Any],
      "autofillSuggestions": autofillSuggestions ?? NSNull(),
      "find": findBar.map { bar -> [String: Any] in
        let frame = bar.convert(bar.bounds, to: nil)
        let height = window.contentView?.bounds.height ?? 0
        return ["text": bar.text, "count": bar.matches.count, "active": bar.matches.active,
                "frame": String(format: "%.1f,%.1f,%.1f,%.1f", frame.minX, height - frame.maxY, frame.width, frame.height)]
      } ?? NSNull(),
      "downloads": downloads.items.map { [
        "id": $0.id, "filename": $0.filename, "state": $0.state, "dangerous": $0.dangerous, "path": $0.path,
        "keepReady": downloadsList?.row(for: $0.id)?.keepReady ?? false,
      ] },
      "downloadsOpen": downloadsOpen,
      "library": libraryDebug,
      "downloadAnswer": downloads.lastAnswer ?? NSNull(),
      "bookmarks": bookmarksState,
      "downloadsButton": {
        let button = sidebar.downloadsAnchor
        guard !button.isHidden, let height = window.contentView?.bounds.height else { return "" }
        let frame = button.convert(button.bounds, to: nil)
        return String(format: "%.1f,%.1f", frame.minX, height - frame.maxY)
      }(),
      "extensions": extensions.items.map { ["id": $0.id, "name": $0.name, "enabled": $0.enabled] },
      "extensionPopup": extensions.popupURL ?? NSNull(),
      "extensionPopupView": extensions.popupViewState ?? NSNull(),
      "siteControls": siteControls?.state ?? NSNull(),
      "sidebarOverToolbar": (root.subviews.firstIndex(of: sidebar.superview === root ? sidebar : floating) ?? -1)
        > (root.subviews.firstIndex(of: toolbar) ?? 0),
      "installPrompt": extensions.promptState ?? NSNull(),
      "engine": ["chromium": RayCoreEngine.shared?.chromiumVersion ?? ""],
      "displayAsleep": CGDisplayIsAsleep(window.screen?.displayID ?? CGMainDisplayID()) != 0,
      // A password or card number copied from Settings is concealed: never in this log.
      "pasteboard": (SettingsPasteboard.isConcealed ? "<concealed>" : Self.pasteboard.string(forType: .string)) ?? NSNull(),
      "notes": notes.state,
      "linkPreview": linkPreview.debug,
      "swipeIndicator": swipeIndicator.debug,
      "historyList": historyListState,
      "panels": panels.state,
      "noteText": notes.text,
      "realLightsHidden": [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].allSatisfy {
        window.standardWindowButton($0)?.isHidden ?? true
      },
      "sidebarFrames": sidebar.debugFrames,
      "sidebarResize": sidebarResizeState,
      "sidebar": [
        "favorites": self.state.favorites.map(describe),
        "pinned": self.state.pinned.map(describe),
        "today": self.state.today.map(describe),
        "spaces": spacesDebug(describe),
        "selection": sidebar.selection.map(\.id.uuidString),
        "drag": sidebar.debugDrag ?? NSNull(),
        "tabGroups": groups.debug,
        "folderIcons": sidebar.debugFolderIcons,
        "iconPicker": iconPicker?.debug ?? NSNull(),
        "iconPickerAnimations": FolderIconPicker.animations,
        "changesAnimated": SidebarView.changesAnimated, "iconSets": RowSymbols.sets,
        "activeInView": sidebar.debugActiveInView, "emptyDoubleClicks": sidebar.emptyDoubleClicks,
        "hidden": self.state.sidebarHidden,
        "peeking": peeking,
        "dockFromPeek": ["docking": dockingFromPeek, "frames": dockFrames, "leftmost": Double(dockLeftmost)] as [String: Any],
      ] as [String: Any],
      "commandBar": commandBar.map { bar in
        [
          "mode": commandBarMode.rawValue, "query": bar.typed, "field": bar.field.stringValue, "completion": bar.inlineCompletion ?? NSNull(), "selected": bar.selectedIndex,
          "filledRow": bar.filledRow ?? NSNull(),
          "scope": Self.debugScope(of: bar) ?? NSNull(),
          "offered": bar.offered.map { ["name": $0.name, "keyword": $0.keyword] } ?? NSNull(),
          "hint": bar.hintText ?? NSNull(), "pulses": bar.pulses, "lineOffsets": bar.lineOffsets,
          "rowsFullyVisible": bar.rowsFullyVisible,
          "firstVisibleRow": bar.shownRows.first, "visibleRows": bar.shownRows.count,
          "work": [
            "builds": Suggestions.work.builds, "scanned": Suggestions.work.scanned, "matched": Suggestions.work.matched,
            "rowsMade": Suggestions.work.rowsMade, "parses": Suggestions.work.parses, "ms": Suggestions.work.ms,
            "maxMs": Suggestions.work.maxMs,
          ] as [String: Any],
          "rows": bar.suggestions.map { row -> [String: Any] in
            var logged: [String: Any] = ["kind": row.kindName, "title": row.title, "detail": row.detail]
            if row.suggested { logged["suggested"] = true }
            if let space = row.space { logged["space"] = space }
            if case .tab(let tab) = row.kind {
              logged["tab"] = tab.tab.map { Int($0.tabId) } ?? -1
              logged["entry"] = tab.id.uuidString
            }
            if case .search(let url) = row.kind { logged["url"] = url }
            if case .history(let url) = row.kind { logged["url"] = url }
            if case .bookmark(let url) = row.kind { logged["url"] = url }
            if case .url(let url) = row.kind { logged["url"] = url }
            return logged
          },
        ] as [String: Any]
      } ?? NSNull(),
      "tabs": tabs.map { tab in
        [
          "id": Int(tab.tabId), "url": tab.url, "title": tab.title, "security": ConnectionLook.level(tab.securityInfo) ?? NSNull(),
          "visible": !tab.view.isHidden && tab.view.superview != nil, "zoom": tab.zoomFactor, "canGoBack": tab.canGoBack,
        ] as [String: Any]
      },
    ]
    // Settings (test builds only, like the rest of this log).
    func tabID(_ entry: SidebarEntry) -> Any { entry.isLive ? Int(entry.tab!.tabId) : NSNull() }
    state["settings"] = RaySettings.shared.debug
    state["settingsWindow"] = SettingsWindowController.shared.debug
    state["passwordsPane"] = PasswordsPaneContent.shared.debug
    state["autofillPane"] = AutofillPaneContent.shared.debug
    state["updater"] = Updater.shared.debug
    state["general"] = GeneralSystem.shared.debug
    state["defaultBrowserAsk"] = DefaultBrowserAsk.shared.debug
    state["onboarding"] = onboarding?.debug ?? NSNull()
    state["jumpCloudRelay"] = JumpCloudRelay.shared.debug
    state["chromeCommand"] = lastChromeCommand.map { ["name": $0.name, "ran": $0.ran] as [String: Any] } ?? NSNull()
    state["safeStorage"] = ["mode": safeStorage.mode.rawValue, "note": safeStorage.note, "moved": safeStorage.moved]
    state["menuKeys"] = [
      "copyURL": MainMenu.keyEquivalent(of: #selector(AppController.copyURL(_:))) ?? NSNull(),
      "toggleSidebar": MainMenu.keyEquivalent(of: #selector(AppController.toggleSidebar(_:))) ?? NSNull(),
      "settings": MainMenu.keyEquivalent(of: #selector(AppController.showSettings(_:))) ?? NSNull(),
      "savePage": MainMenu.keyEquivalent(of: #selector(AppController.savePage(_:))) ?? NSNull(),
      "openLittleRayInRay": MainMenu.keyEquivalent(of: #selector(AppController.openLittleRayInRay(_:))) ?? NSNull(),
    ] as [String: Any]
    state["shortcuts"] = MenuShortcuts.debug
    state["hangs"] = HangWatch.debug
    state["welcomeAgainItem"] = MainMenu.alternateInfo(of: #selector(AppController.showWelcomeAgain(_:))) ?? NSNull()
    state["pageFullscreen"] = pageFullscreenDebug
    state["dragPeek"] = dragPeekState
    state["popupWindows"] = PopupWindow.all.map(\.debug)
    state["littleRays"] = LittleRay.all.map(\.debug)
    state["littleRaySteps"] = LittleRay.steps
    state["back"] = ["enabled": canGoBack, "tooltip": backToolTip, "lastPress": HistoryButton.lastPress]
    state["recentOrder"] = switcherOrder(self.state.allEntries.filter { $0.isLive && !$0.isFolder }).map(tabID)
    state["recentlyClosed"] = ClosedTabsMenu.shared.debug(for: self)
    state["looks"] = AppLook.debug.merging([
      "window": window.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? "dark" : "light",
    ]) { _, new in new }
    state["undo"] = UndoCloseTab.shared.debug
    state["sidebarUndo"] = sidebarUndo.debug
    state["hapticTicks"] = SidebarView.hapticTicks
    state["tabSwitcher"] = tabSwitcher.debug.merging(["pictureCopies": tabPictures.copies]) { $1 }
    state["tabPictures"] = tabPictures.ids.map(\.uuidString)
    guard let data = try? JSONSerialization.data(withJSONObject: state),
          let json = String(data: data, encoding: .utf8) else { return }
    TestEnvironment.writeError("[ray-state] \(json)\n")
  }
}

private extension NSScreen {
  var displayID: CGDirectDisplayID? { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
}
