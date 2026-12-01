import AppKit
import QuartzCore

// MARK: Note view

/// One note: the shadow, the glass or solid body with its hairline edge, and the content, which a new note in the
/// same spot crossfades while the box reshapes on the spring.
final class NoteView: NSView {
  let spot: NoteSpot
  private(set) var note: Note
  private(set) var serial: Int
  private weak var notes: Notes?
  private let body = NSView()
  private let backdrop = SurfaceBackdrop(radius: NoteView.radius)
  private var content: NoteContentView
  private var sizeSpring: Spring!
  private var fromSize = NSSize.zero
  private(set) var targetSize = NSSize.zero
  private(set) var currentSize = NSSize.zero
  private(set) var leaving = false
  /// Just made: a centre note takes its row at once instead of moving into it.
  var isNew = true
  private var hideWork: DispatchWorkItem?
  private var hideAt: Date?
  private var hovering = false
  private var shownAt = Date()
  var style: String { backdrop.style }
  static let radius: CGFloat = 12

  init(note: Note, serial: Int, notes: Notes) {
    spot = note.spot
    self.note = note
    self.serial = serial
    self.notes = notes
    content = NoteContentView(note: note)
    super.init(frame: .zero)
    wantsLayer = true
    body.wantsLayer = true
    body.layer?.cornerRadius = Self.radius
    body.layer?.cornerCurve = .continuous
    body.layer?.masksToBounds = true
    addSubview(body)
    body.addSubview(backdrop)
    sizeSpring = Spring(value: 1, response: Spring.response, dampingRatio: Spring.dampingRatio) { [weak self] t in
      guard let self else { return }
      self.currentSize = NSSize(width: self.fromSize.width + (self.targetSize.width - self.fromSize.width) * t,
                                height: self.fromSize.height + (self.targetSize.height - self.fromSize.height) * t)
      self.notes?.place(self)
    }
    content.onPress = { [weak self] index, button in self?.pressed(index, from: button) }
    body.addSubview(content)
    targetSize = content.size(limit: notes.maxWidth)
    fromSize = targetSize
    currentSize = targetSize
    notes.place(self)
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel(note.text)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  // MARK: Note look

  /// The backdrop follows the setting by itself; this repaints at once (the observer runs a turn later).
  func applyStyle() {
    backdrop.apply()
  }

  func refreshColors() {
    backdrop.refreshColors()
    content.refreshColors()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshColors()
  }

  override func layout() {
    super.layout()
    body.frame = bounds
    backdrop.frame = body.bounds
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    SurfaceBackdrop.shadow(on: self, radius: Self.radius)
    CATransaction.commit()
    for case let content as NoteContentView in body.subviews {
      content.frame = anchored(content.laidSize, in: bounds.size)
    }
  }

  /// Content keeps to the note's anchor (its corner or centre) while the box reshapes under it.
  private func anchored(_ size: NSSize, in box: NSSize) -> NSRect {
    let x: CGFloat
    if spot.isLeading { x = 0 } else if spot.isCenter { x = (box.width - size.width) / 2 } else { x = box.width - size.width }
    return NSRect(x: x.rounded(), y: ((box.height - size.height) / 2).rounded(), width: size.width, height: size.height)
  }

  var truncated: Bool { content.truncated }

  // MARK: Note motion

  private var reduce: Bool { Notes.reduceMotion }

  func enter() {
    guard let layer else { return }
    notes?.step("entered")
    announce()
    if !reduce {
      let slide = springAnimation("transform.translation.y", from: spot.isTop ? 8 : -8, to: 0)
      layer.add(slide, forKey: "enter")
    }
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 0
    fade.toValue = 1
    fade.duration = 0.16
    fade.timingFunction = CAMediaTimingFunction(controlPoints: 0, 0, 0.2, 1)
    layer.opacity = 1
    layer.add(fade, forKey: "fade")
    arm()
  }

  private func springAnimation(_ keyPath: String, from: CGFloat, to: CGFloat) -> CASpringAnimation {
    Spring.caAnimation(keyPath: keyPath, from: from, to: to)
  }

  /// A new note in this spot: the same shape updates its words in place (a download's size so far), a figure rolls
  /// its changed digits, anything else crossfades while the box reshapes.
  func replace(with new: Note, serial: Int) {
    let old = note
    note = new
    self.serial = serial
    setAccessibilityLabel(new.text)
    if content.canUpdate(to: new) {
      content.update(to: new)
      if old.figure { notes?.step("rolled") }
    } else {
      notes?.step("reshaped")
      let outgoing = content
      content = NoteContentView(note: new)
      content.onPress = { [weak self] index, button in self?.pressed(index, from: button) }
      body.addSubview(content)
      content.frame = anchored(content.size(limit: notes?.maxWidth ?? 400), in: currentSize)
      outgoing.onPress = nil
      fade(outgoing, to: 0, duration: 0.12, delay: 0) { outgoing.removeFromSuperview() }
      content.layer?.opacity = 0
      fade(content, to: 1, duration: 0.18, delay: reduce ? 0 : 0.07)
      announce()
    }
    shownAt = Date()
    resize(to: content.size(limit: notes?.maxWidth ?? 400))
    arm()
  }

  private func fade(_ view: NSView, to opacity: Float, duration: CFTimeInterval, delay: CFTimeInterval,
                    done: (() -> Void)? = nil) {
    guard let layer = view.layer else { return }
    let animation = CABasicAnimation(keyPath: "opacity")
    animation.fromValue = layer.presentation()?.opacity ?? layer.opacity
    animation.toValue = opacity
    animation.duration = duration
    animation.beginTime = CACurrentMediaTime() + delay
    animation.fillMode = .backwards
    animation.timingFunction = CAMediaTimingFunction(controlPoints: opacity == 0 ? 0.4 : 0, 0, opacity == 0 ? 1 : 0.2, 1)
    CATransaction.begin()
    CATransaction.setCompletionBlock(done)
    layer.opacity = opacity
    layer.add(animation, forKey: "fade")
    CATransaction.commit()
  }

  private func resize(to size: NSSize) {
    guard size != targetSize else { return }
    fromSize = currentSize
    targetSize = size
    if reduce || window == nil {
      sizeSpring.jump(to: 1)
    } else {
      sizeSpring.jump(to: 0)
      sizeSpring.animate(to: 1, in: self)
    }
  }

  /// The page got narrower or wider: the content may need to truncate, or may have room again.
  func contentLimitChanged() {
    let size = content.size(limit: notes?.maxWidth ?? 400)
    guard size != targetSize else { return }
    targetSize = size
    fromSize = size
    sizeSpring.jump(to: 1)
  }

  /// 160 ms back toward its edge, fading; then gone.
  func leave() {
    guard !leaving, let layer else { return }
    leaving = true
    hideWork?.cancel()
    notes?.step("left")
    let group = CAAnimationGroup()
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = layer.presentation()?.opacity ?? 1
    fade.toValue = 0
    var animations: [CAAnimation] = [fade]
    if !reduce {
      let lift = CABasicAnimation(keyPath: "transform.translation.y")
      lift.fromValue = 0
      lift.toValue = spot.isTop ? 6 : -6
      animations.append(lift)
    }
    group.animations = animations
    group.duration = 0.16
    group.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 1, 1)
    group.fillMode = .forwards
    group.isRemovedOnCompletion = false
    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak self] in self?.removeNow() }
    layer.opacity = 0
    layer.removeAnimation(forKey: "enter")
    layer.add(group, forKey: "leave")
    CATransaction.commit()
    notes?.gone(self)
  }

  /// Off the page at once (a new note took the spot while this one was leaving).
  func removeNow() {
    hideWork?.cancel()
    leaving = true
    removeFromSuperview()
    notes?.gone(self)
  }

  // MARK: Note timing

  private func arm(after delay: TimeInterval? = nil) {
    hideWork?.cancel()
    hideWork = nil
    guard let lifetime = note.lifetime, !hovering else { return }
    let wait = delay ?? lifetime
    let work = DispatchWorkItem { [weak self] in self?.leave() }
    hideWork = work
    hideAt = Date().addingTimeInterval(wait)
    DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
  }

  /// Hovering holds the note; leaving it gives back what was left, and at least 1.2 s.
  func hover(_ on: Bool) {
    guard on != hovering else { return }
    hovering = on
    if on {
      hideWork?.cancel()
    } else {
      arm(after: max(1.2, hideAt.map { $0.timeIntervalSinceNow } ?? 1.2))
    }
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                   owner: self, userInfo: nil))
  }

  override func mouseEntered(with event: NSEvent) { hover(true) }
  override func mouseExited(with event: NSEvent) { hover(false) }

  // MARK: Note buttons

  /// A note that asks ignores clicks for its first 0.5 s, so a click meant for the page never answers it.
  private func pressed(_ index: Int, from button: NSView) {
    guard !leaving, note.actions.indices.contains(index) else { return }
    let early = note.asks && Date().timeIntervalSince(shownAt) < 0.5
    notes?.notePressed(early: early)
    guard !early else { return }
    let action = note.actions[index]
    if action.closesNote { leave() }
    action.run(button)
  }

  func press(_ number: Int) -> Bool {
    guard let button = content.button(number - 1) else { return false }
    pressed(number - 1, from: button)
    return true
  }

  private func announce() {
    let text = [note.text, note.detail].compactMap { $0 }.joined(separator: ", ")
    NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                         userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
  }
}

// MARK: Note content

/// What a note says, laid out for one of three shapes: a figure ("110%"), one line (icon, text, buttons), or two
/// lines (a tile, text over detail, buttons).
final class NoteContentView: NSView {
  private(set) var note: Note
  private var icon: NoteIconView?
  private let title = NSTextField(labelWithString: "")
  private let detail = NSTextField(labelWithString: "")
  private var buttons: [NoteButton] = []
  private var figure: NoteFigureView?
  private let tile = CALayer()
  var onPress: ((Int, NSView) -> Void)?
  private(set) var laidSize = NSSize.zero
  private var limit: CGFloat = 400

  private static let lineHeight: CGFloat = 40
  private static let figureHeight: CGFloat = 34
  private static let titleFont = NSFont.systemFont(ofSize: 13, weight: .medium)
  private static let boldFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
  private static let detailFont = NSFont.systemFont(ofSize: 12)

  init(note: Note) {
    self.note = note
    super.init(frame: .zero)
    wantsLayer = true
    if note.figure {
      let figure = NoteFigureView(text: note.text)
      addSubview(figure)
      self.figure = figure
      return
    }
    if let kind = note.icon {
      let icon = NoteIconView(kind)
      addSubview(icon)
      self.icon = icon
    }
    for label in [title, detail] {
      label.lineBreakMode = .byTruncatingTail
      label.maximumNumberOfLines = 1
      label.cell?.truncatesLastVisibleLine = true
      addSubview(label)
    }
    title.font = note.detail == nil ? Self.titleFont : Self.boldFont
    title.stringValue = note.text
    detail.font = Self.detailFont
    detail.textColor = .secondaryLabelColor
    detail.stringValue = note.detail ?? ""
    detail.isHidden = note.detail == nil
    if note.detail != nil, icon != nil {
      tile.cornerRadius = 8
      tile.cornerCurve = .continuous
      layer?.insertSublayer(tile, at: 0)
    }
    for (index, action) in note.actions.enumerated() {
      let primary = note.asks && index == note.actions.count - 1 && action.title != nil && !action.destructive
      let button = NoteButton(action, primary: primary)
      button.onClick = { [weak self, weak button] in
        guard let self, let button else { return }
        self.onPress?(index, button)
      }
      addSubview(button)
      buttons.append(button)
    }
    refreshColors()
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }

  private var twoLines: Bool { note.detail != nil }

  func button(_ index: Int) -> NSView? { buttons.indices.contains(index) ? buttons[index] : nil }

  /// The same shape with new words or progress: changed in place, no crossfade.
  func canUpdate(to new: Note) -> Bool {
    if note.figure || new.figure { return note.figure && new.figure }
    let sameIcon: Bool
    switch (note.icon, new.icon) {
    case (.progress, .progress), (nil, nil): sameIcon = true
    case let (a?, b?): sameIcon = a == b
    default: sameIcon = false
    }
    return sameIcon && (note.detail == nil) == (new.detail == nil) && note.text == new.text && note.asks == new.asks
      && note.actions.map(\.label) == new.actions.map(\.label)
  }

  /// Buttons keep their place: a press goes by index to the note shown now.
  func update(to new: Note) {
    note = new
    if let figure { figure.set(new.text) }
    if case .progress(let value)? = new.icon { icon?.progress = value }
    detail.stringValue = new.detail ?? ""
    needsLayout = true
  }

  func size(limit: CGFloat) -> NSSize {
    self.limit = limit
    let size: NSSize
    if let figure {
      size = NSSize(width: min(limit, figure.naturalWidth + 26), height: Self.figureHeight)
    } else {
      let natural = naturalWidth
      size = NSSize(width: min(limit, natural), height: twoLines ? 52 : Self.lineHeight)
    }
    laidSize = NSSize(width: ceil(size.width), height: size.height)
    frame.size = laidSize
    needsLayout = true
    return laidSize
  }

  private func textWidth(_ label: NSTextField) -> CGFloat {
    ceil((label.stringValue as NSString).size(withAttributes: [.font: label.font!]).width) + 4
  }

  private var buttonsWidth: CGFloat {
    buttons.isEmpty ? 0 : buttons.map(\.width).reduce(0, +) + CGFloat(buttons.count - 1) * 6
  }

  private var naturalWidth: CGFloat {
    let words = twoLines ? max(textWidth(title), textWidth(detail)) : textWidth(title)
    if twoLines {
      let lead: CGFloat = icon == nil ? 13 : 11 + 30 + 11
      return lead + words + (buttons.isEmpty ? 14 : 10 + buttonsWidth + 10)
    }
    let lead: CGFloat = icon == nil ? 15 : 12 + 18 + 9
    return lead + words + (buttons.isEmpty ? 15 : 3 + 9 + buttonsWidth + 6)
  }

  var truncated: Bool {
    guard figure == nil else { return false }
    layoutSubtreeIfNeeded()
    return title.frame.width < textWidth(title) - 4 || (!detail.isHidden && detail.frame.width < textWidth(detail) - 4)
  }

  override func layout() {
    super.layout()
    let size = laidSize
    if let figure {
      figure.frame = NSRect(x: 13, y: ((size.height - figure.lineHeight) / 2).rounded(), width: size.width - 26,
                            height: figure.lineHeight)
      return
    }
    var right = size.width - (twoLines ? 10 : 6)
    for button in buttons.reversed() {
      right -= button.width
      button.frame = NSRect(x: right, y: ((size.height - 28) / 2).rounded(), width: button.width, height: 28)
      right -= 6
    }
    let wordsRight = buttons.isEmpty ? size.width - (twoLines ? 14 : 15) : (buttons.first?.frame.minX ?? size.width) - (twoLines ? 10 : 12)
    var x: CGFloat
    if twoLines {
      x = icon == nil ? 13 : 11
      if let icon {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tile.frame = CGRect(x: x, y: ((size.height - 30) / 2).rounded(), width: 30, height: 30)
        CATransaction.commit()
        icon.frame = NSRect(x: x + 6, y: ((size.height - 18) / 2).rounded(), width: 18, height: 18)
        x += 30 + 11
      }
      let titleHeight = ceil(title.intrinsicContentSize.height), detailHeight = ceil(detail.intrinsicContentSize.height)
      let top = ((size.height - titleHeight - detailHeight) / 2).rounded()
      title.frame = NSRect(x: x - 2, y: top, width: max(0, wordsRight - x + 2), height: titleHeight)
      detail.frame = NSRect(x: x - 2, y: top + titleHeight, width: max(0, wordsRight - x + 2), height: detailHeight)
    } else {
      x = icon == nil ? 15 : 12
      if let icon {
        icon.frame = NSRect(x: x, y: ((size.height - 18) / 2).rounded(), width: 18, height: 18)
        x += 18 + 9
      }
      // One line tall and centred: a label draws from the top of its frame.
      let height = ceil(title.intrinsicContentSize.height)
      title.frame = NSRect(x: x - 2, y: ((size.height - height) / 2).rounded(), width: max(0, wordsRight - x + 2), height: height)
    }
  }

  func refreshColors() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      tile.backgroundColor = ProfileColor.mix(ProfileColor.accent, over: SurfaceBackdrop.solidFill, 0.12, dark: 0.22).cgColor
    }
    title.textColor = .labelColor
    icon?.refreshColors()
    figure?.refreshColors()
    buttons.forEach { $0.needsDisplay = true }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshColors()
  }
}
