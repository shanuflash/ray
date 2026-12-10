import AppKit

// The JumpCloud relay's status in a Little Ray (docs/mocks/little-ray-relay.html, option B): a band between the header row
// and the page card, which slides the card down on the sidebar's spring and takes a note's text, icon and one button. It
// fades instead of sliding with Reduce Motion. Little Ray has no Notes of its own.

final class RelayStrip: NSView {
  static let height: CGFloat = 28

  private let label = NSTextField(labelWithString: "")
  private let button = NSButton(title: "", target: nil, action: nil)
  private var icon: NoteIconView?
  private var action: NoteAction?
  private var hide: DispatchWorkItem?
  private lazy var spring = Spring(value: 0, response: Spring.response, dampingRatio: Spring.dampingRatio) { [weak self] _ in
    self?.onMove?()
  }
  /// The strip's height or fade changed: its owner lays out again.
  var onMove: (() -> Void)?
  private(set) var text = ""

  /// How far in it is, 0 to 1 (the spring's value; a fade's alpha with Reduce Motion).
  var amount: CGFloat { spring.value }
  var isShown: Bool { spring.target > 0.5 }
  /// The height the owner reserves for it now, in whole points.
  var reserved: CGFloat { (Self.height * amount).rounded() }

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.masksToBounds = true
    layer?.cornerRadius = 9
    layer?.cornerCurve = .continuous
    label.font = .systemFont(ofSize: 11.5)
    label.textColor = .labelColor
    label.lineBreakMode = .byTruncatingTail
    button.isBordered = false
    button.font = .systemFont(ofSize: 11.5, weight: .semibold)
    button.target = self
    button.action = #selector(pressed)
    isHidden = true
    [label, button].forEach(addSubview)
    refreshColors()
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshColors()
  }

  private func refreshColors() {
    effectiveAppearance.performAsCurrentDrawingAppearance {
      layer?.backgroundColor = ProfileColor.accent.withAlphaComponent(0.14).cgColor
      button.contentTintColor = ProfileColor.accent
    }
  }

  /// Shows a note's text and icon (and its button): held until the result replaces it, or for the note's own time.
  func show(_ note: Note) {
    hide?.cancel()
    text = note.text
    action = note.actions.last
    label.stringValue = note.text
    icon?.removeFromSuperview()
    icon = note.icon.map { kind in
      let view = NoteIconView(kind)
      addSubview(view)
      return view
    }
    button.title = action?.title ?? ""
    button.isHidden = action == nil
    refreshColors()
    isHidden = false
    if Notes.reduceMotion {
      spring.jump(to: 1)
      alphaValue = 0
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.15
        animator().alphaValue = 1
      }
    } else if drawsFrames {
      alphaValue = 1
      spring.animate(to: 1, in: self)
    } else {
      alphaValue = 1
      spring.jump(to: 1)
    }
    if let seconds = note.lifetime {
      let item = DispatchWorkItem { [weak self] in self?.dismiss() }
      hide = item
      DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }
    needsLayout = true
    onMove?()
  }

  func dismiss() {
    hide?.cancel()
    guard isShown else { return }
    if Notes.reduceMotion {
      spring.jump(to: 0)
      NSAnimationContext.runAnimationGroup({ context in
        context.duration = 0.15
        animator().alphaValue = 0
      }, completionHandler: { [weak self] in
        guard let self, !self.isShown else { return }
        self.isHidden = true
        self.onMove?()
      })
      onMove?()
    } else if drawsFrames {
      spring.animate(to: 0, in: self)
    } else {
      spring.jump(to: 0)
    }
  }

  /// A window nobody sees gets no display link ticks, so a spring would never finish.
  private var drawsFrames: Bool { window?.occlusionState.contains(.visible) == true }

  @objc private func pressed() {
    guard let action else { return }
    action.run(self)
    if action.closesNote { dismiss() }
  }

  /// The strip's view and its content for the owner's current layout: `width` wide, `reserved` tall.
  override func layout() {
    super.layout()
    if !isShown, spring.value < 0.001, !spring.isMoving { isHidden = true }
    let size = NSSize(width: bounds.width, height: Self.height)
    let labelHeight = label.intrinsicContentSize.height
    let iconWidth: CGFloat = icon == nil ? 0 : 18 + 6
    button.sizeToFit()
    let buttonWidth: CGFloat = button.isHidden ? 0 : button.frame.width + 10
    let textWidth = min(label.intrinsicContentSize.width, max(0, size.width - 24 - iconWidth - buttonWidth))
    let total = iconWidth + textWidth + buttonWidth
    var x = ((size.width - total) / 2).rounded()
    // Anchored at the bottom: the content rises into place as the band opens.
    let top = bounds.height - size.height + (size.height - 18) / 2
    icon?.frame = NSRect(x: x, y: top, width: 18, height: 18)
    x += iconWidth
    label.frame = NSRect(x: x, y: bounds.height - size.height + ((size.height - labelHeight) / 2).rounded(),
                         width: textWidth, height: labelHeight)
    x += textWidth + 10
    button.frame = NSRect(x: x, y: bounds.height - size.height + ((size.height - button.frame.height) / 2).rounded(),
                          width: button.frame.width, height: button.frame.height)
    label.alphaValue = min(1, amount * 1.6)
  }

  var debug: [String: Any] {
    ["text": text, "shown": isShown, "height": reserved, "button": action?.title ?? NSNull(),
     "icon": icon == nil ? "none" : "yes"]
  }
}
