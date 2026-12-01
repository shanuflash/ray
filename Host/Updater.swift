import AppKit
import Sparkle

/// Ray's self-update, Sparkle 2. Starts in the real app only (a test build must not reach the feed) and stays off while
/// SUPublicEDKey isn't a real EdDSA key, since Sparkle errors on every launch without one. Updates are trusted by
/// that EdDSA signature, not the code signature.
final class Updater: NSObject {
  static let shared = Updater()

  private var controller: SPUStandardUpdaterController?
  private(set) var offReason: String? = "not started"

  func start() {
    guard controller == nil else { return }
    // No HTTP cache for the app's own downloads: macOS's shared URLCache kept GitHub's `latest/download` redirect
    // despite its `no-cache`, so an old feed was reused. Set before Sparkle builds its URLSession.
    URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0, directory: nil)
    if TestEnvironment.isTestBuild {
      offReason = "test build"
      return
    }
    guard Self.hasRealPublicKey else {
      offReason = "no public key"
      return
    }
    controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    offReason = nil
  }

  static var hasRealPublicKey: Bool {
    guard let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String else { return false }
    return Data(base64Encoded: key.trimmingCharacters(in: .whitespacesAndNewlines))?.count == 32
  }

  /// Sparkle's updater while it runs.
  var updater: SPUUpdater? { controller?.updater }

  var canCheck: Bool { controller?.updater.canCheckForUpdates ?? false }

  func checkForUpdates(_ sender: Any?) { controller?.checkForUpdates(sender) }

  var debug: [String: Any] {
    [
      "started": controller != nil, "reason": offReason ?? NSNull(),
      "feed": Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? NSNull(),
      "urlCacheBytes": URLCache.shared.diskCapacity + URLCache.shared.memoryCapacity,
    ]
  }
}
