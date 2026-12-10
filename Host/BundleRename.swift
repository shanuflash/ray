import Foundation

// Finder, the Dock, Launchpad and Spotlight name an app by its folder, so the app has to be Ray.app. But Sparkle
// installs an update over the running app's own path, and copies from 0.15 (when the app was called Stingray) live in
// Stingray.app. On its first launch there, the app renames its folder to Ray.app and starts again from the new path
// (execv: same process, before anything else runs, so nothing has a file open inside the bundle yet). A rename keeps
// the folder's file id, so the Dock's item (a bookmark) follows it; the bundle id, data dir and keychain item don't
// depend on the folder's name.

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
