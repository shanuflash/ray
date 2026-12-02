import AppKit
import UniformTypeIdentifiers

enum AddressInput {
  /// The default search engine's results address, `%s` for the query: Settings › Search. The app points this at the
  /// chosen engine at launch (`SearchEngines.install`); until then, and in the unit tests, Google.
  static var searchTemplate: String { searchTemplateSource() }
  static var searchTemplateSource: () -> String = { googleSearchTemplate }
  static let googleSearchTemplate = TestEnvironment["RAY_SEARCH_URL"] ?? "https://www.google.com/search?q=%s"

  private static let passThroughSchemes: Set<String> = ["http", "https", "file", "chrome", "about", "data", "view-source"]

  /// Ray's name for the engine's own pages: ray://settings is chrome://settings.
  static let internalScheme = "ray"

  static func url(for input: String) -> String? {
    var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    if text.lowercased().hasPrefix(internalScheme + "://") {
      text = "chrome://" + text.dropFirst(internalScheme.count + 3)
      if let alias = settingsPath(of: text).flatMap({ raySettingsAliases[$0] }) { text = "chrome://settings/" + alias }
    } else if text.lowercased().hasPrefix(viewSource + internalScheme + "://") {
      text = viewSource + "chrome://" + text.dropFirst(viewSource.count + internalScheme.count + 3)
    }
    if let colon = text.firstIndex(of: ":") {
      let scheme = text[..<colon].lowercased()
      if scheme == "javascript" { return nil }
      if passThroughSchemes.contains(scheme) && !looksLikeHostAndPort(text) { return text }
    }
    if !text.contains(" "), let host = hostPart(of: text), isHost(host) {
      return (isLocal(host) ? "http://" : "https://") + text
    }
    return searchURL(searchTemplate, query: text)
  }

  /// Chrome settings pages Ray's own Settings window stands in for, and the pane each opens: Appearance and behavior
  /// (`/appearance`, `/fonts`) and Profiles (`/people` and below), neither of which the engine's page has any more, so
  /// an address to one of them goes to the window, never to a page that would show something else. Then
  /// `ray://settings/<pane>` for each pane with content of Ray's own and no Chrome page by that name. One line per pane,
  /// a blank line between, so panes added in parallel merge cleanly.
  private static let nativeSettingsPaths: [String: String] = [
    "appearance": "appearance", "fonts": "appearance",
    "people": "spaces", "profiles": "spaces", "manageprofile": "spaces", "account": "appearance",

    "spaces": "spaces",
    "googleservices": "appearance", "signout": "appearance", "importdata": "appearance",

    "general": "general",

    "tabs": "tabs",

    "passwords": "passwords",

    "autofill": "autofill", "addresses": "autofill", "payments": "autofill",

    "shortcuts": "shortcuts",

    "about": "about",

    "content": "privacy", "content/all": "privacy", "content/sitedetails": "privacy", "content/zoomlevels": "privacy",

    "extensions": "extensions",

    "search": "search", "searchengines": "search",
  ]

  /// `ray://settings/<name>` addresses whose Chrome namesake is another page: `ray://settings/privacy` is Ray's Privacy
  /// pane (Chrome's Site settings), while `chrome://settings/privacy` stays Chrome's Privacy and security page. One line
  /// per pane.
  private static let raySettingsAliases: [String: String] = [
    "privacy": "content",
  ]

  /// What follows `chrome://settings/` in a `chrome://` or `ray://` settings address (lowercased, no slashes at the
  /// ends), or nil for any other address. The address is a URL the engine or `url(for:)` gave, never something a page
  /// said about itself.
  private static func settingsPath(of url: String) -> String? {
    guard let components = URLComponents(string: url.trimmingCharacters(in: .whitespacesAndNewlines)),
          let scheme = components.scheme?.lowercased(), scheme == "chrome" || scheme == internalScheme,
          components.host?.lowercased() == "settings", components.user == nil, components.password == nil
    else { return nil }
    return components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
  }

  /// The pane of Ray's own Settings window that a `chrome://settings/<page>` (or `ray://`) address stands for; Chrome's
  /// other settings pages still load as they are.
  static func nativeSettingsPane(for url: String) -> String? {
    guard let path = settingsPath(of: url) else { return nativePagePane(of: url) }
    let ray = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix(internalScheme + "://")
    return nativeSettingsPaths[ray ? raySettingsAliases[path] ?? path : path] ?? nativePagePane(of: url)
  }

  /// Engine pages other than settings that a pane of the window stands for, by host, whatever their path:
  /// chrome://password-manager (and its /passwords, /checkup, /settings) is Settings › Passwords.
  private static let nativePages: [String: String] = [
    "password-manager": "passwords",
  ]

  private static func nativePagePane(of url: String) -> String? {
    guard let components = URLComponents(string: url.trimmingCharacters(in: .whitespacesAndNewlines)),
          let scheme = components.scheme?.lowercased(), scheme == "chrome" || scheme == internalScheme,
          components.user == nil, components.password == nil, let host = components.host?.lowercased() else { return nil }
    return nativePages[host]
  }

  /// Whether `url` is a results page of the default search engine (Chromium's `IsSearchURL`): what you typed became a
  /// search, and history's old searches never lead the command bar.
  static func isSearch(_ url: String) -> Bool {
    url.hasPrefix(searchTemplate.replacingOccurrences(of: "%s", with: ""))
  }

  static func bracketed(host: String) -> String {
    host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
  }

  static func host(of url: String) -> String {
    let host = URLComponents(string: url)?.host?.lowercased() ?? ""
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }

  static func registrableDomain(_ host: String) -> String {
    let labels = host.split(separator: ".")
    guard labels.count > 2, let last = labels.last else { return host }
    let second = labels[labels.count - 2]
    let take = last.count == 2 && second.count <= 3 ? 3 : 2
    return labels.suffix(take).joined(separator: ".")
  }

  static func autocompletes(candidateHost: String, typedHost: String?, query: String, trusted: Bool = false) -> Bool {
    autocompletes(
      candidateHost: candidateHost, domain: registrableDomain(candidateHost), typedHost: typedHost,
      lowercasedQuery: query.lowercased(), trusted: trusted)
  }

  static func autocompletes(
    candidateHost: String, domain: String, typedHost: String?, lowercasedQuery query: String, trusted: Bool
  ) -> Bool {
    guard !candidateHost.isEmpty else { return false }
    if let typedHost { return candidateHost == typedHost }
    if domain.hasPrefix(query) { return true }
    // A site you use (an open tab, or one you go to) completes on its whole host too ("shanu" → shanu.surveysparrow.com).
    // A one-off visit doesn't, so a lookalike ("google" → google.com.evil.tld) never completes from a single click.
    return trusted && candidateHost.hasPrefix(query)
  }

  static func pillText(for url: String) -> String {
    guard !url.isEmpty else { return "" }
    let components = URLComponents(string: url)
    if components?.scheme?.lowercased() == "chrome", let host = components?.host, !host.isEmpty {
      return internalScheme + "://" + host
    }
    // The ASCII (punycode) host, never the Unicode one: Ray has no IDN spoof checker, and a Cyrillic `аpple.com`
    // must not read as apple.com.
    if let host = components?.encodedHost, !host.isEmpty {
      return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
    let scheme = (components?.scheme ?? url.split(separator: ":").first.map(String.init) ?? "").lowercased()
    switch scheme {
    case "view-source":
      guard let inner = unwrapped(url)?.inner, URLComponents(string: inner)?.scheme != nil else { return viewSource }
      return viewSource + pillText(for: inner)
    case "about":
      return "about:" + (components?.path ?? "")
    case "file":
      return "file: " + ((components?.path ?? "") as NSString).lastPathComponent
    case "blob":
      let inner = URLComponents(string: String(url.dropFirst(5)))?.host ?? ""
      return inner.isEmpty ? "blob:" : "blob: " + inner
    default:
      return scheme.isEmpty ? "" : scheme + ":"
    }
  }

  static func display(for url: String) -> String {
    if let (wrapper, inner) = unwrapped(url) { return wrapper + display(for: inner) }
    guard var components = URLComponents(string: url), components.host != nil else { return url }
    components.user = nil
    components.password = nil
    let text = components.string ?? url
    if components.scheme?.lowercased() == "chrome" { return internalScheme + text.dropFirst("chrome".count) }
    return text
  }

  // MARK: Address display

  static let viewSource = "view-source:"

  /// Schemes whose address is another URL: Chrome shows the scheme, then the inner URL formatted as any other, with its
  /// host as the emphasized part (`AutocompleteInput::ParseForEmphasizeComponents`).
  private static let wrapperSchemes = [viewSource, "blob:", "filesystem:"]

  /// A `view-source:`, `blob:` or `filesystem:` address split into its wrapper (lowercased) and the URL inside; nil
  /// for any other address. One level only, as in Chrome: an inner URL that is itself wrapped isn't taken apart.
  static func unwrapped(_ url: String) -> (wrapper: String, inner: String)? {
    let lower = url.lowercased()
    guard let wrapper = wrapperSchemes.first(where: { lower.hasPrefix($0) }) else { return nil }
    let inner = String(url.dropFirst(wrapper.count))
    let innerLower = inner.lowercased()
    guard !inner.isEmpty, !wrapperSchemes.contains(where: { innerLower.hasPrefix($0) }) else { return nil }
    return (wrapper, inner)
  }

  /// The URL whose host an address is about: the inner one of a wrapped address (`unwrapped`), else the address.
  /// The address is the engine's (the tab's URL), never anything a page said about itself.
  static func innerURL(of url: String) -> String { unwrapped(url)?.inner ?? url }

  /// The page address bar's text: a grey lead (the wrapper of a `view-source:` or `blob:` address), the host (no scheme
  /// or www., port kept; medium weight), then the rest, percent-encoded as the URL has it, grey. `user:pass@` never shows.
  struct AddressParts: Equatable {
    var lead = ""
    var host = ""
    var trail = ""
    var text: String { lead + host + trail }
  }

  static func addressParts(for url: String) -> AddressParts {
    guard !url.isEmpty else { return AddressParts() }
    if let (wrapper, inner) = unwrapped(url) {
      var parts = addressParts(for: inner)
      // An inner part with no scheme (`blob:null/…`) is no URL to take apart.
      guard URLComponents(string: inner)?.scheme != nil, !parts.host.isEmpty else {
        return AddressParts(host: pillText(for: url))
      }
      parts.lead = wrapper + parts.lead
      return parts
    }
    let shown = display(for: url)
    guard let components = URLComponents(string: shown), let host = components.encodedHost, !host.isEmpty else {
      return AddressParts(host: pillText(for: url))
    }
    if components.scheme == internalScheme { return AddressParts(host: shown) }
    let bareHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    let port = components.port.map { ":\($0)" } ?? ""
    var trail = components.percentEncodedPath == "/" ? "" : components.percentEncodedPath
    if let query = components.percentEncodedQuery { trail += "?" + query }
    if let fragment = components.percentEncodedFragment { trail += "#" + fragment }
    if !trail.isEmpty, !trail.hasPrefix("/") { trail = "/" + trail }
    return AddressParts(host: bareHost + port, trail: trail)
  }

  // MARK: Search templates

  /// The longest search address a site search may have.
  static let longestSearchTemplate = 2048
  private static let searchTermsProbe = "ray-search-terms"

  /// A search address the user gave a site search (Settings › Search), if Ray will search with it: http or https with
  /// a host, `%s` where the query goes (in the path, query or fragment, never the host or port), no `user:pass@`, no
  /// spaces or control characters, at most 2,048 characters. Nil for anything else: `javascript:`, `data:`, `file:`,
  /// `chrome:` and an address without `%s` are never search addresses.
  static func siteSearchTemplate(_ text: String) -> String? {
    let template = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !template.isEmpty, template.utf8.count <= longestSearchTemplate, template.contains("%s"),
          !template.unicodeScalars.contains(where: {
            CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
          })
    else { return nil }
    let probe = template.replacingOccurrences(of: "%s", with: searchTermsProbe)
    guard let components = URLComponents(string: probe), let scheme = components.scheme?.lowercased(),
          scheme == "http" || scheme == "https", let host = components.host, !host.isEmpty,
          !host.lowercased().contains(searchTermsProbe), components.user == nil, components.password == nil
    else { return nil }
    return template
  }

  /// `query` searched with `template`: percent-encoded (spaces, `&`, `+`, `=`, `?` and `#` too) in place of each `%s`.
  static func searchURL(_ template: String, query: String) -> String {
    let encoded = query.addingPercentEncoding(
      withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))) ?? query
    return template.replacingOccurrences(of: "%s", with: encoded)
  }

  /// A site search's results for `query`; nil when its template isn't one Ray searches with (`siteSearchTemplate`).
  static func siteSearchURL(_ template: String, query: String) -> String? {
    siteSearchTemplate(template).map { searchURL($0, query: query) }
  }

  // MARK: Opens from other apps

  /// The document types Ray opens from Finder, as Info.plist declares them: HTML and XHTML (what macOS needs to list Ray
  /// as a web browser) and PDF (an alternate, so Preview stays the default).
  static let documentTypes = ["public.html", "public.xhtml", "com.adobe.pdf"]

  /// Chrome's longest URL (url::kMaxURLChars); anything longer from another app is refused.
  private static let longestLink = 2 * 1024 * 1024

  /// A link another app handed Ray (a click in Mail, `open -a Ray <url>`), as the address to load: http or https
  /// with a host, nothing else. Never `javascript:`, `data:`, `file:` or the engine's own pages: another app can
  /// send any URL it likes, and Chrome only takes web URLs from a launch too (`ValidateLaunchUrlWebSafe`).
  static func link(fromOtherApp url: URL) -> String? {
    let text = url.absoluteString
    guard text.utf8.count <= longestLink, let components = URLComponents(string: text),
          let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
          let host = components.host, !host.isEmpty else { return nil }
    return Self.url(for: text)
  }

  /// A file another app or Finder asked Ray to open (a document open, never a `file:` link), as its `file:` address:
  /// only an existing local regular file whose type is one of `documentTypes`. A symlink counts as the file it points
  /// to. Opening one is the user's choice in Finder, as typing a `file:` address is.
  static func document(fromOtherApp url: URL) -> String? {
    guard url.isFileURL, url.host.map({ $0.isEmpty || $0 == "localhost" }) ?? true, url.user == nil else { return nil }
    let file = url.standardizedFileURL.resolvingSymlinksInPath()
    guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .contentTypeKey]),
          values.isRegularFile == true, let type = values.contentType,
          documentTypes.contains(where: { UTType($0).map(type.conforms(to:)) ?? false }) else { return nil }
    return Self.url(for: URL(fileURLWithPath: file.path).absoluteString)
  }

  // MARK: Typed addresses

  private static func hostPart(of text: String) -> String? {
    let end = text.firstIndex(where: { "/?#".contains($0) }) ?? text.endIndex
    let authority = text[..<end]
    let host = authority.split(separator: "@").last.map(String.init) ?? String(authority)
    if host.hasPrefix("[") { return host }
    return host.split(separator: ":").first.map(String.init)
  }

  private static func looksLikeHostAndPort(_ text: String) -> Bool {
    guard let colon = text.firstIndex(of: ":") else { return false }
    let rest = text[text.index(after: colon)...]
    let port = rest.prefix(while: { $0.isNumber })
    return !port.isEmpty && (port.endIndex == rest.endIndex || "/?#".contains(rest[port.endIndex]))
  }

  private static func isHost(_ host: String) -> Bool {
    if isLocal(host) { return true }
    let labels = host.split(separator: ".", omittingEmptySubsequences: false)
    guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }) else { return false }
    guard let tld = labels.last, tld.count >= 2 else { return false }
    return tld.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
  }

  private static func isLocal(_ host: String) -> Bool {
    if host == "localhost" || host.hasSuffix(".localhost") || host.hasPrefix("[") { return true }
    let parts = host.split(separator: ".")
    return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil }
  }
}

/// How the address shows a page's connection. Chrome counts loopback hosts as trustworthy and never warns on them; Ray
/// also stays quiet on `*.localhost` and `*.test`, names that only ever point at the user's own dev servers. Plain http
/// elsewhere gets a grey open lock; red is kept for a certificate error on a real site.
enum ConnectionLook: Equatable {
  case quiet, local, open, partly, broken

  /// A tab's level from the engine's `securityInfo`, read as Chrome reads it: an https page with no certificate yet (a
  /// navigation still on its way) has none. The engine says `certificateError` with no errors there.
  static func level(_ info: [String: Any]) -> String? {
    guard let level = info["level"] as? String else { return nil }
    if level == "certificateError", (info["certificateErrors"] as? [Any])?.isEmpty ?? true { return "none" }
    return level
  }

  /// `level` is the engine's security level for the tab (`secure`, `mixed`, `insecure`, `certificateError`, …).
  /// `url` is the tab's address; a `view-source:` or `blob:` one is judged by the URL inside, the page the engine's
  /// level is for.
  static func of(level: String?, url: String) -> ConnectionLook {
    let components = URLComponents(string: AddressInput.innerURL(of: url))
    let level = level ?? (components?.scheme == "http" ? "insecure" : "none")
    switch level {
    case "insecure", "certificateError":
      if isDevHost(components?.host ?? "") { return .local }
      return level == "insecure" ? .open : .broken
    case "mixed": return .partly
    default: return .quiet
    }
  }

  static func isDevHost(_ host: String) -> Bool {
    let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".test") || host == "::1" { return true }
    let parts = host.split(separator: ".", omittingEmptySubsequences: false)
    return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil } && parts[0] == "127"
  }

  var symbol: String? {
    switch self {
    case .quiet, .local: return nil
    case .open: return "lock.open.fill"
    case .partly: return "lock.trianglebadge.exclamationmark.fill"
    case .broken: return "lock.slash.fill"
    }
  }

  var tint: NSColor {
    switch self {
    case .broken: return .systemRed
    case .partly: return .systemOrange
    default: return .tertiaryLabelColor
    }
  }

  var label: String {
    switch self {
    case .open: return "Not secure"
    case .partly: return "Partly secure"
    case .broken: return "Certificate not valid"
    default: return ""
    }
  }
}

// MARK: Copied links

extension AddressInput {
  // Tracking parameters dropped from a copied link (⇧⌘C, Copy URL as Markdown), as Arc's copy did. The list is Ardia's
  // (`packages/core/src/cleanUrl.ts`, Apache-2.0).
  private static let trackerParams: Set<String> = [
    "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "gad_source", "gad_campaignid", "_ga", "_gl", "srsltid",
    "fbclid", "igshid", "msclkid", "twclid", "ttclid", "li_fat_id", "yclid", "ysclid", "rdt_cid", "epik",
    "mc_cid", "mc_eid", "_hsenc", "_hsmi", "__hssc", "__hstc", "__hsfp", "hsctatracking", "mkt_tok", "elqtrackid",
    "elqtrack", "vero_id", "vero_conv", "_kx", "__s",
    "oly_anon_id", "oly_enc_id", "_openstat", "wickedid", "rb_clickid", "s_cid", "irclickid", "cjevent", "sscid",
    "zanpid", "ranmid", "raneaid", "ransiteid", "trk_contact", "trk_msg", "trk_module", "trk_sid",
  ]
  private static let trackerPrefixes = ["utm_", "pk_", "mtm_", "piwik_", "matomo_", "hsa_", "stm_"]
  private static let siteTrackers: [(hosts: [String], params: Set<String>, prefixes: [String])] = [
    (["youtube.com", "youtu.be", "music.youtube.com"], ["si", "pp", "feature"], []),
    (["open.spotify.com"], ["si", "nd", "context"], []),
    (["instagram.com"], ["igsh", "img_index"], []),
    (["x.com", "twitter.com"], ["s", "t", "ref_src", "ref_url"], []),
    (["threads.net", "threads.com"], ["xmt", "slof"], []),
    (["tiktok.com"], ["is_from_webapp", "sender_device", "sender_web_id", "_r", "_t"], []),
    (["linkedin.com"], ["trk", "trackingid", "lipi", "midtoken", "midsig", "trkemail", "eid"], []),
    (["reddit.com"], ["share_id", "ref_source", "ref_campaign"], []),
    (["medium.com"], ["source"], []),
    (["facebook.com"], ["mibextid", "sfnsn", "rdid", "share_url"], []),
    (["amazon.com", "amazon.co.uk", "amazon.de", "amazon.fr", "amazon.it", "amazon.es", "amazon.ca", "amazon.co.jp",
      "amazon.in", "amazon.com.au"],
     ["_encoding", "psc", "ref", "ref_", "tag", "linkcode", "linkid", "camp", "creative", "creativeasin", "content-id",
      "crid", "sprefix", "qid", "sr", "dib", "dib_tag"], ["pd_rd_", "pf_rd_"]),
  ]

  /// `url` without its tracking parameters (http and https only); everything else, the order and encoding of what's
  /// kept and the fragment, unchanged.
  static func withoutTrackers(_ url: String) -> String {
    guard let query = url.firstIndex(of: "?") else { return url }
    let fragment = url.firstIndex(of: "#")
    if let fragment, fragment < query { return url }
    guard let parts = URLComponents(string: url), let scheme = parts.scheme?.lowercased(),
          scheme == "http" || scheme == "https" else { return url }
    let host = (parts.host ?? "").lowercased()
    let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    let sites = siteTrackers.filter { $0.hosts.contains { bare == $0 || bare.hasSuffix(".\($0)") } }
    func tracks(_ raw: Substring) -> Bool {
      let name = (String(raw).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(raw)).lowercased()
      if trackerParams.contains(name) || trackerPrefixes.contains(where: name.hasPrefix) { return true }
      return sites.contains { $0.params.contains(name) || $0.prefixes.contains(where: name.hasPrefix) }
    }
    let base = url[..<query]
    let queryEnd = fragment ?? url.endIndex
    let pairs = url[url.index(after: query)..<queryEnd].split(separator: "&", omittingEmptySubsequences: false)
    let kept = pairs.filter { !$0.isEmpty && !tracks($0.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)[0]) }
    guard kept.count != pairs.count else { return url }
    return base + (kept.isEmpty ? "" : "?" + kept.joined(separator: "&")) + url[queryEnd...]
  }
}
