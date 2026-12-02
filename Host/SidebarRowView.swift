import AppKit

protocol Liftable: NSView {
  func setLifted(_ lifted: Bool)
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
  let folderIcon = FolderIconView()
  var folderCount = 0
  private let countLabel = NSTextField(labelWithString: "")
  private var showsCount = false
  private var folderIsOpen = true
  var onClose: (() -> Void)?
  var onSound: (() -> Void)?
  private let icon = NSImageView()
  var iconFaded: Bool { icon.alphaValue < 1 }
  /// Right after the favicon, an 18 × 16 pt button with a 12 pt speaker, shown while the tab plays or is muted, never hidden
  /// by the hover's close button.
  private let soundButton = NSButton()
  private(set) var soundShown: SidebarView.Sound?
  /// The share mark, in the sound mark's slot (the sound mark moves after it): the shared tab's filled screen in the profile's
  /// colour, the sharing tab's red dot. Its click stops the share.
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
  /// The close button is an unloaded pinned tab's ×, which removes the pin.
  private(set) var removesPin = false
  private var closeMark = "xmark"
  private let fill = CALayer()
  static let fillInset: CGFloat = 3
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
    // Titles 14 pt regular, the host under them 11 pt.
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

  func setHovered(_ on: Bool) {
    guard hovered != on else { return }
    hovered = on
    updateClose()
    updateFolderIcon(animated: true)
    needsDisplay = true
  }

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
    // A middle click closes a tab; it never removes a pin.
    if event.buttonNumber == 2, closable, !removesPin { onClose?() }
  }

  override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() ?? super.menu(for: event) }

  var iconView: NSView { isFolderRow ? folderIcon : icon }

  @objc private func close() { onClose?() }

  /// What the close button does to an entry: a Today tab closes, a loaded pinned tab or favorite closes and stays, an
  /// unloaded pinned tab's pin goes.
  static func closeAction(for entry: SidebarEntry) -> SidebarRowAction {
    if entry.kind == .today { return .close }
    return entry.kind == .pinned && !entry.isLive && !entry.isFolder ? .removePinned : .unload
  }

  /// For tests: the close button's click, as a click on it would (hover or not); its mark, or nil with none.
  func pressClose() -> String? {
    guard closable, !isFolderRow else { return nil }
    // The mark shown when pressed: closing redraws the row.
    let mark = closeMark
    close()
    return mark
  }
  @objc private func toggleSound() { onSound?() }
  @objc private func stopSharing() { onShare?() }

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
    // Arc's: − closes a loaded pinned tab or favorite and keeps it; × closes a Today tab or removes an unloaded pinned
    // one. An unloaded favorite has none.
    closable = entry.kind == .today || entry.isLive || entry.kind == .pinned
    if case .removePinned = Self.closeAction(for: entry) { removesPin = true } else { removesPin = false }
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
    // A closed tab shows its title alone; the host only tells you a pinned tab has wandered off its page.
    let showsHost = entry.isLive && entry.isAwayFromPinned
    subtitle.isHidden = !showsHost || entry.host.isEmpty || entry.host == entry.displayTitle
    closeMark = entry.kind == .today || removesPin ? "xmark" : "minus"
    let close = RowSymbols.named(closeMark, label: removesPin ? "Remove Pinned Tab" : entry.kind == .today ? "Close" : "Close and Keep Pinned")
    if closeButton.image !== close { closeButton.image = close }
    toolTip = away ? "Click the icon to go back to the pinned page" : nil
    updateClose()
    needsLayout = true
    needsDisplay = true
  }

  private func showFolder(_ entry: SidebarEntry) {
    isFolderRow = true
    selected = false
    away = false
    closable = false
    removesPin = false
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

  var chevronTip: String {
    guard let own = chevron.layer, let rowLayer = layer else { return "" }
    let middle = own.convert(CGPoint(x: own.bounds.midX, y: own.bounds.midY), to: rowLayer)
    let tip = own.convert(CGPoint(x: own.bounds.maxX, y: own.bounds.midY), to: rowLayer)
    let down: CGFloat = rowLayer.isGeometryFlipped ? 1 : -1
    let middleY = rowLayer.isGeometryFlipped ? middle.y : rowLayer.bounds.height - middle.y
    return String(format: "%.1f,%.1f,%.1f,%.1f", tip.x - middle.x, down * (tip.y - middle.y), middle.x, middleY)
  }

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

  var doneButtonFrame: NSRect? { editor == nil ? nil : doneButton.convert(doneButton.bounds, to: nil) }

  var renameLook: String? {
    guard let editor else { return nil }
    return String(format: "%d,%.1f,%.1f", closeButton.isHidden && countLabel.isHidden ? 0 : 1, editor.frame.minX - title.frame.minX,
                  editor.frame.minY - title.frame.minY)
  }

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
    // The share and sound marks between the favicon and the title (or the pinned tab's slash), which move over for them.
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

enum Lift {
  static func shadow(_ layer: CALayer?, _ on: Bool, radius: CGFloat) {
    guard let layer else { return }
    layer.shadowOpacity = on ? 0.3 : 0
    layer.shadowRadius = 10
    layer.shadowOffset = CGSize(width: 0, height: -3)
    layer.shadowColor = NSColor.black.cgColor
    layer.shadowPath = on ? CGPath(roundedRect: layer.bounds, cornerWidth: radius, cornerHeight: radius, transform: nil) : nil
  }
}
