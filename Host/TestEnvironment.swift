import Foundation

enum TestEnvironment {
  #if RAY_TEST_HOOKS
  static let isTestBuild = true
  static subscript(key: String) -> String? { ProcessInfo.processInfo.environment[key] }
  #else
  static let isTestBuild = false
  static subscript(key: String) -> String? { nil }
  #endif

  static func log(_ message: @autoclosure () -> String) {
    guard isTestBuild else { return }
    writeError("[ray] \(message())\n")
  }

  /// Writes to stderr without raising: once a test runner has closed its end of the pipe, `write(_:)` throws an
  /// Objective-C exception that ends the app.
  static func writeError(_ text: String) {
    try? FileHandle.standardError.write(contentsOf: Data(text.utf8))
  }
}
