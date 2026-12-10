import Foundation

// Finder, the Dock, Launchpad and Spotlight name an app by its folder, so the app has to be Ray.app. But Sparkle
// installs an update over the running app's own path, and copies from 0.15 (when the app was called Stingray) live in
// Stingray.app. On its first launch there, the app renames its folder to Ray.app and starts again from the new path
// (execv: same process, before anything else runs, so nothing has a file open inside the bundle yet). The Dock keeps
// its items as plain paths, not bookmarks, so a kept item would point at the old folder and show a question mark: the
// rename points it at the new one. The bundle id, data dir and keychain item don't depend on the folder's name.

enum BundleRename {
  /// Folders the app was installed under before.
  static let oldNames: Set<String> = ["Stingray.app"]
  static let newName = "Ray.app"

  static func moveIfNeeded() {
    // Test builds only when a check asks (it runs a copy named Stingray.app in a temporary folder).
    guard !TestEnvironment.isTestBuild || TestEnvironment["RAY_TEST_BUNDLE_RENAME"] == "1" else { return }
    let bundle = Bundle.main.bundleURL
    guard oldNames.contains(bundle.lastPathComponent), let executable = Bundle.main.executableURL?.lastPathComponent
    else { return }
    // Not from a disk image or App Translocation's read-only copy, and never over an existing Ray.app.
    let path = bundle.path
    guard !path.hasPrefix("/Volumes/"), !path.contains("/AppTranslocation/") else { return }
    let folder = bundle.deletingLastPathComponent()
    let target = folder.appendingPathComponent(newName)
    let files = FileManager.default
    guard !files.fileExists(atPath: target.path), files.isWritableFile(atPath: folder.path) else { return }
    do { try files.moveItem(at: bundle, to: target) } catch { return }
    if !TestEnvironment.isTestBuild { repointDock(from: bundle, to: target) }
    let program = target.appendingPathComponent("Contents/MacOS").appendingPathComponent(executable).path
    var arguments = CommandLine.arguments
    if arguments.isEmpty { arguments = [program] } else { arguments[0] = program }
    var cArguments = arguments.map { strdup($0) } + [nil]
    execv(program, &cArguments)
    // execv returns only when it failed: put the folder back, and this launch carries on as before.
    for argument in cArguments { free(argument) }
    try? files.moveItem(at: target, to: bundle)
  }

  /// Points the Dock's kept item for `old` at `new`, drops the Dock's icon cache and restarts the Dock, which reads its
  /// items only when it starts.
  private static func repointDock(from old: URL, to new: URL) {
    let dock = "com.apple.dock" as CFString, key = "persistent-apps" as CFString
    guard var apps = CFPreferencesCopyAppValue(key, dock) as? [[String: Any]] else { return }
    let newString = URL(fileURLWithPath: new.path, isDirectory: true).absoluteString
    var changed = false
    for index in apps.indices {
      guard var tile = apps[index]["tile-data"] as? [String: Any], var file = tile["file-data"] as? [String: Any],
            let string = file["_CFURLString"] as? String, URL(string: string)?.path == old.path
      else { continue }
      file["_CFURLString"] = newString
      file["_CFURLStringType"] = 15
      tile["file-data"] = file
      tile["file-label"] = new.deletingPathExtension().lastPathComponent
      tile.removeValue(forKey: "book")
      apps[index]["tile-data"] = tile
      changed = true
    }
    guard changed else { return }
    CFPreferencesSetAppValue(key, apps as CFArray, dock)
    CFPreferencesAppSynchronize(dock)
    // The Dock's icon cache can hold a question mark for the new path (from 0.15.0's rename the other way), and it
    // outlives a restart.
    var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
    if confstr(_CS_DARWIN_USER_CACHE_DIR, &buffer, buffer.count) > 0 {
      let cache = URL(fileURLWithPath: String(cString: buffer)).appendingPathComponent("com.apple.dock.iconcache")
      try? FileManager.default.removeItem(at: cache)
    }
    let restart = Process()
    restart.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
    restart.arguments = ["Dock"]
    try? restart.run()
  }
}
