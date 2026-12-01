import AppKit

/// Ray's Dock tile plug-in (Contents/PlugIns/RayDockTile.docktileplugin). While Ray isn't running the Dock asks this
/// bundle what to draw, so the chosen app icon stays after quitting. The choice is the app's `appIcon` preference; the
/// artwork is Resources/AppIcons/<name>.png. A test build's notice name differs, so it never reaches the real plug-in.
/// The default icon is the bundle's own (no content view). Never writes anything.
@objc(RayDockTilePlugIn)
final class RayDockTilePlugIn: NSObject, NSDockTilePlugIn {
  private var dockTile: NSDockTile?
  private var observer: NSObjectProtocol?

  /// The app: this bundle is <app>/Contents/PlugIns/RayDockTile.docktileplugin.
  private lazy var app: Bundle? = {
    let url = Bundle(for: RayDockTilePlugIn.self).bundleURL
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return Bundle(url: url)
  }()

  func setDockTile(_ dockTile: NSDockTile?) {
    if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
    observer = nil
    self.dockTile = dockTile
    guard dockTile != nil, let bundleId = app?.bundleIdentifier else { return }
    observer = DistributedNotificationCenter.default().addObserver(
      forName: Notification.Name("\(bundleId).appIconChanged"), object: nil, queue: .main
    ) { [weak self] note in self?.show(note.userInfo?["icon"] as? String) }
    CFPreferencesAppSynchronize(bundleId as CFString)
    show(CFPreferencesCopyAppValue("appIcon" as CFString, bundleId as CFString) as? String)
  }

  private func show(_ name: String?) {
    guard let dockTile else { return }
    // Only a plain icon name: it becomes a file name in the app's Resources.
    if let name, name != "stingray", !name.isEmpty, name.allSatisfy({ $0.isLetter || $0 == "-" }),
       let url = app?.url(forResource: name, withExtension: "png", subdirectory: "AppIcons"),
       let artwork = NSImage(contentsOf: url) {
      let view = NSImageView(frame: NSRect(origin: .zero, size: dockTile.size))
      view.image = AppIconCanvas.dockImage(artwork: artwork)
      view.imageScaling = .scaleProportionallyUpOrDown
      dockTile.contentView = view
    } else {
      // The bundle's own icon: leave the tile alone unless it was drawn over, so the Dock keeps the system's layered
      // icon (macOS 26's Dark, Clear and Tinted looks) instead of a flat picture.
      guard dockTile.contentView != nil else { return }
      dockTile.contentView = nil
    }
    dockTile.display()
  }

  deinit {
    if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
  }
}
