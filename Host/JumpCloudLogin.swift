import AppKit
import Security

// MARK: Login pages

enum JumpCloudLogin {
  /// The hosts whose login page triggers a relay, and the user console Chrome signs in on for each. JumpCloud's SAML/OIDC
  /// endpoints (sso.…) send an unsigned-in user to the console's /login with the flow in its query.
  static let hosts: [String: String] = [
    "console.jumpcloud.com": "console.jumpcloud.com",
    "console.eu.jumpcloud.com": "console.eu.jumpcloud.com",
    "sso.jumpcloud.com": "console.jumpcloud.com",
    "sso.eu.jumpcloud.com": "console.eu.jumpcloud.com",
  ]

  /// The user login route of JumpCloud's login UI (`loginRoutes.user`); /login/admin and the rest are left alone.
  static let paths: Set<String> = ["/login", "/login/"]

  /// The step-up page, when it asks for JumpCloud Go (its `durt` factor): an app's policy wants a fresh check on a session
  /// Ray already has. Chrome answers it on the same page, with only these keys of its query.
  static let stepUpPaths: Set<String> = ["/login/stepup", "/login/stepup/"]
  static let stepUpKeys: Set<String> = ["factors", "step", "mfaType"]

  struct Match: Equatable {
    let origin: String
    /// Where Chrome signs in: the console's own login page, never the app's flow (Chrome must not use up its one-time SAML
    /// request).
    let relayURL: String
    let consoleHost: String
    var stepUp = false
  }

  /// The login page a committed navigation landed on: the host from the engine's committed origin (https, no port), the
  /// path from the tab's address only when that address is on the same origin.
  static func match(committedOrigin: String?, url: String) -> Match? {
    guard let origin = committedOrigin, let parts = URLComponents(string: origin), parts.scheme == "https",
          parts.port == nil, let host = parts.host?.lowercased(), let console = hosts[host],
          RayCoreTab.origin(forURL: url) == origin, let address = URLComponents(string: url) else { return nil }
    if paths.contains(address.path) {
      return Match(origin: origin, relayURL: "https://\(console)/login", consoleHost: console)
    }
    let items = address.queryItems ?? []
    guard stepUpPaths.contains(address.path), items.contains(where: { item in
      ["factors", "mfaType"].contains(item.name) && (item.value ?? "").split(separator: ",").contains("durt")
    }) else { return nil }
    var relay = URLComponents()
    relay.scheme = "https"
    relay.host = console
    relay.path = "/login/stepup"
    relay.queryItems = items.filter { stepUpKeys.contains($0.name) }
    guard let relayURL = relay.string else { return nil }
    return Match(origin: origin, relayURL: relayURL, consoleHost: console, stepUp: true)
  }

  /// Where a tab goes after a step-up: walking back from its current entry through JumpCloud's own pages, the login page
  /// that carried the app's sign-in (`continuation`, JumpCloud's pending request, which the step-up was for); else the page
  /// before them, the app's own, whose sign-in now passes on the fresh session; else nowhere.
  enum AfterStepUp: Equatable {
    case go(String)
    case back(Int)
    case stay
  }

  static func afterStepUp(_ entries: [[String: Any]], consoleHost: String) -> AfterStepUp {
    guard let current = entries.firstIndex(where: { $0["current"] as? Bool == true }) else { return .stay }
    for index in stride(from: current - 1, through: 0, by: -1) {
      let url = entries[index]["url"] as? String ?? ""
      guard let parts = URLComponents(string: url), let host = parts.host?.lowercased() else { return .stay }
      if isJumpCloudDomain(host) {
        if host == consoleHost, paths.contains(parts.path), let next = continuation(of: url, consoleHost: consoleHost) {
          return .go(next)
        }
        continue
      }
      return ["http", "https"].contains(parts.scheme?.lowercased() ?? "") ? .back(index - current) : .stay
    }
    return .stay
  }

  /// The tab's page moved on to JumpCloud's user console by itself (its script, no new document): signed in.
  static func reachedConsole(_ url: String) -> Bool {
    let path = URLComponents(string: url)?.path.lowercased() ?? ""
    return path.hasPrefix("/userconsole") && !path.contains("login")
  }

  static func isSignedIn(_ url: String, consoleHost: String) -> Bool {
    guard let parts = URLComponents(string: url), parts.scheme == "https", parts.host?.lowercased() == consoleHost
    else { return false }
    let path = parts.path.lowercased()
    return path.hasPrefix("/userconsole") && !path.contains("login") && !(parts.fragment ?? "").lowercased().contains("login")
  }

  /// Where the login page goes once signed in when it signs in for an app (`context` sso or oauth, with `redirectTo`):
  /// JumpCloud's `ssoRedirectUrl` or `oauthRedirectUrl` followed by `redirectTo`, as the login UI builds it. The page only
  /// goes there after a sign-in it did itself; loaded already signed in, it stays on the form, so after a relay Ray goes
  /// there instead of reloading. nil for a plain login or anything that would leave JumpCloud's own SSO or console host.
  static func continuation(of url: String, consoleHost: String) -> String? {
    guard consoleHost.hasPrefix("console."), let items = URLComponents(string: url)?.queryItems,
          let context = items.first(where: { $0.name == "context" })?.value,
          let target = items.first(where: { $0.name == "redirectTo" })?.value, !target.isEmpty else { return nil }
    let host: String, base: String
    switch context {
    case "sso": host = "sso." + consoleHost.dropFirst("console.".count); base = "https://\(host)/"
    case "oauth": host = consoleHost; base = "https://\(host)/userconsole/oauth2/"
    default: return nil
    }
    let next = target.hasPrefix(base) ? target : base + target.drop(while: { $0 == "/" })
    guard let parts = URLComponents(string: next), parts.scheme == "https", parts.host?.lowercased() == host,
          parts.port == nil, parts.user == nil, parts.password == nil else { return nil }
    return next
  }

  /// jumpcloud.com or a subdomain, on a dot boundary (a cookie's domain may lead with a dot).
  static func isJumpCloudDomain(_ domain: String) -> Bool {
    var host = domain.lowercased()
    if host.hasPrefix(".") { host.removeFirst() }
    return host == "jumpcloud.com" || host.hasSuffix(".jumpcloud.com")
  }

  /// One cookie from Chrome's `Storage.getCookies`, as the engine's `ac_cookies_import` takes it; nil for any other
  /// domain. Session cookies (no expiry) stay session cookies.
  static func cookie(from json: [String: Any]) -> Cookie? {
    guard let name = json["name"] as? String, let value = json["value"] as? String,
          let domain = json["domain"] as? String, let path = json["path"] as? String,
          isJumpCloudDomain(domain) else { return nil }
    let session = json["session"] as? Bool ?? false
    let expires = (json["expires"] as? NSNumber)?.doubleValue ?? -1
    var partition: CookiePartition?
    if let key = json["partitionKey"] as? [String: Any], let site = key["topLevelSite"] as? String {
      partition = CookiePartition(topLevelSite: site, crossSite: key["hasCrossSiteAncestor"] as? Bool ?? false)
    }
    return Cookie(
      domain: domain, name: name, value: SecretBytes(Array(value.utf8)), path: path,
      expires: session || expires <= 0 ? nil : expires * 1000,
      secure: json["secure"] as? Bool ?? false, httpOnly: json["httpOnly"] as? Bool ?? false,
      sameSite: (json["sameSite"] as? String)?.lowercased() ?? "unspecified",
      priority: (json["priority"] as? String)?.lowercased() ?? "medium", partition: partition,
      sourceScheme: (json["sourceScheme"] as? String)?.lowercased() ?? "unset",
      sourcePort: (json["sourcePort"] as? NSNumber)?.intValue ?? -1)
  }
}
