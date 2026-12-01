import Foundation

// Ray became Stingray in 0.15.0. Finder, the Dock, Launchpad and Spotlight name an app by its folder, so the app has
// to be Stingray.app. But Sparkle installs an update over the running app's own path, so a copy from 0.14.0 or older
// receives 0.15.0 as Ray.app. On its first launch there, it renames its folder to Stingray.app and starts again from
// the new path (execv: same process, before anything else runs, so nothing has a file open inside the bundle yet).
// The Dock's item follows the rename (it keeps a bookmark, not a path); the bundle id, data dir and keychain item
// don't depend on the folder's name.

enum BundleRename {
  static let oldName = "Ray.app"
  static let newName = "Stingray.app"

  static func moveIfNeeded() {
    // Test builds only when a check asks (it runs a copy named Ray.app in a temporary folder).
    guard !TestEnvironment.isTestBuild || TestEnvironment["RAY_TEST_BUNDLE_RENAME"] == "1" else { return }
    let bundle = Bundle.main.bundleURL
    guard bundle.lastPathComponent == oldName, let executable = Bundle.main.executableURL?.lastPathComponent else { return }
    // Not from a disk image or App Translocation's read-only copy, and never over an existing Stingray.app.
    let path = bundle.path
    guard !path.hasPrefix("/Volumes/"), !path.contains("/AppTranslocation/") else { return }
    let folder = bundle.deletingLastPathComponent()
    let target = folder.appendingPathComponent(newName)
    let files = FileManager.default
    guard !files.fileExists(atPath: target.path), files.isWritableFile(atPath: folder.path) else { return }
    do { try files.moveItem(at: bundle, to: target) } catch { return }
    let program = target.appendingPathComponent("Contents/MacOS").appendingPathComponent(executable).path
    var arguments = CommandLine.arguments
    if arguments.isEmpty { arguments = [program] } else { arguments[0] = program }
    var cArguments = arguments.map { strdup($0) } + [nil]
    execv(program, &cArguments)
    // execv returns only when it failed: put the folder back, and this launch carries on as before.
    for argument in cArguments { free(argument) }
    try? files.moveItem(at: target, to: bundle)
  }
}
