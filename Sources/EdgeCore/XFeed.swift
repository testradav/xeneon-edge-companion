import Foundation

// The X feed widget reads the signed-in user's home timeline through the X API, which charges for
// every resource it returns (pay-per-use). Everything here is pure logic, so it can be tested.

// MARK: - Sign-in

/// OAuth 2.0 Authorization Code with PKCE for the X API as a public client (app type "Native App" in
/// the X Developer Console): the user's own Client ID, no secret, and a loopback redirect. The PKCE
/// verifier and state come from `SpotifyPKCE`, and the callback is read by `SpotifyOAuth.parseCallback`.
public enum XOAuth {
  public static let authorizeEndpoint = URL(string: "https://x.com/i/oauth2/authorize")!
  public static let tokenEndpoint = URL(string: "https://api.x.com/2/oauth2/token")!
  public static let revokeEndpoint = URL(string: "https://api.x.com/2/oauth2/revoke")!
  public static let port: UInt16 = 47824
  /// Registered in the app's settings on X exactly like this: X matches callback URLs exactly and
  /// wants 127.0.0.1, not localhost.
  public static let redirectURI = "http://127.0.0.1:47824/callback"

  /// Posts and their authors; `offline.access` adds a refresh token (without it, a sign-in lasts two hours).
  public static let scopes = ["tweet.read", "users.read", "offline.access"]

  public static func authorizeURL(clientID: String, redirectURI: String = redirectURI, challenge: String, state: String,
                                  scopes: [String] = scopes) -> URL {
    var c = URLComponents(url: authorizeEndpoint, resolvingAgainstBaseURL: false)!
    c.percentEncodedQueryItems = [
      ("response_type", "code"),
      ("client_id", clientID),
      ("redirect_uri", redirectURI),
      ("scope", scopes.joined(separator: " ")),
      ("state", state),
      ("code_challenge", challenge),
      ("code_challenge_method", "S256"),
    ].map { URLQueryItem(name: $0.0, value: SpotifyOAuth.formEscape($0.1)) }
    return c.url!
  }

  /// A public client sends its Client ID in the body and no Authorization header. The code lasts 30 seconds.
  public static func tokenRequestBody(code: String, verifier: String, clientID: String, redirectURI: String = redirectURI) -> Data {
    Data(SpotifyOAuth.formEncode([
      ("grant_type", "authorization_code"),
      ("code", code),
      ("redirect_uri", redirectURI),
      ("client_id", clientID),
      ("code_verifier", verifier),
    ]).utf8)
  }

  public static func refreshRequestBody(refreshToken: String, clientID: String) -> Data {
    Data(SpotifyOAuth.formEncode([
      ("grant_type", "refresh_token"),
      ("refresh_token", refreshToken),
      ("client_id", clientID),
    ]).utf8)
  }

  /// Ends the grant on Disconnect, so the token is no good to anyone who copied it.
  public static func revokeRequestBody(token: String, clientID: String) -> Data {
    Data(SpotifyOAuth.formEncode([
      ("token", token),
      ("token_type_hint", "refresh_token"),
      ("client_id", clientID),
    ]).utf8)
  }

  /// True when a refresh was refused for good (revoked, expired, used up, or another Client ID)
  /// rather than a blip. X answers a bad refresh token with 400 `invalid_request`.
  public static func isSignInGone(status: Int, body: Data?) -> Bool {
    guard (400 ..< 500).contains(status), status != 429 else { return false }
    guard let body, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
          let error = json["error"] as? String else { return status == 401 }
    return ["invalid_request", "invalid_grant", "invalid_client", "unauthorized_client"].contains(error)
  }
}

/// X's tokens parse like any other OAuth 2.0 token response; refresh tokens are single-use, so a
/// refresh replaces both.
public typealias XToken = SpotifyToken

/// The signed-in user, read once from /2/users/me at sign-in and kept with the token, so it is never read again.
public struct XAccount: Codable, Equatable, Sendable {
  public var id: String
  public var username: String
  public var name: String

  public init(id: String, username: String, name: String) {
    self.id = id
    self.username = username
    self.name = name
  }

  /// `{"data": {"id": …, "name": …, "username": …}}`.
  public static func parse(_ data: Data) -> XAccount? {
    struct Response: Decodable { var data: XUserObject? }
    guard let user = (try? JSONDecoder().decode(Response.self, from: data))?.data, let id = user.id, !id.isEmpty else { return nil }
    return XAccount(id: id, username: user.username ?? "", name: user.name.map(XText.decodeEntities) ?? "")
  }
}

// MARK: - Requests

/// Minutes between reads of a feed.
public enum XFeedInterval: Int, Codable, CaseIterable, Sendable {
  case fifteen = 15, thirty = 30, sixty = 60

  public var seconds: TimeInterval { TimeInterval(rawValue * 60) }

  /// The allowed interval nearest to `minutes`; halfway goes to the longer, cheaper one.
  public static func nearest(_ minutes: Int) -> XFeedInterval {
    allCases.min { abs($0.rawValue - minutes) < abs($1.rawValue - minutes) || (abs($0.rawValue - minutes) == abs($1.rawValue - minutes) && $0.rawValue > $1.rawValue) } ?? .fifteen
  }
}

/// One X feed widget's settings. Replies and reposts are left out by X itself (`exclude`), so they
/// aren't paid for; images cost a media read each.
public struct XFeedOptions: Codable, Equatable, Sendable {
  public var hideReplies = false
  public var hideReposts = false
  /// Load image and video thumbnails (`expansions=attachments.media_keys`).
  public var images = true
  public var interval = XFeedInterval.fifteen

  public init() {}

  /// What is asked of X. Widgets asking the same share one feed and one set of reads.
  public var request: XFeedRequest { XFeedRequest(excludeReplies: hideReplies, excludeReposts: hideReposts, media: images) }

  public init(from decoder: Decoder) throws {
    self.init()
    let c = try decoder.container(keyedBy: CodingKeys.self)
    func v<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
    hideReplies = v(.hideReplies, hideReplies)
    hideReposts = v(.hideReposts, hideReposts)
    images = v(.images, images)
    if let minutes = try? c.decodeIfPresent(Int.self, forKey: .interval) { interval = XFeedInterval.nearest(minutes) }
  }
}

/// The parts of a home timeline request that change what comes back.
public struct XFeedRequest: Hashable, Codable, Sendable {
  public var excludeReplies: Bool
  public var excludeReposts: Bool
  public var media: Bool

  public init(excludeReplies: Bool = false, excludeReposts: Bool = false, media: Bool = true) {
    self.excludeReplies = excludeReplies
    self.excludeReposts = excludeReposts
    self.media = media
  }

  /// A stable name, for the cache file.
  public var key: String { "r\(excludeReplies ? 0 : 1)p\(excludeReposts ? 0 : 1)m\(media ? 1 : 0)" }

  public init?(key: String) {
    let chars = Array(key)
    guard chars.count == 6, chars[0] == "r", chars[2] == "p", chars[4] == "m",
          let r = Int(String(chars[1])), let p = Int(String(chars[3])), let m = Int(String(chars[5])),
          [r, p, m].allSatisfy({ $0 == 0 || $0 == 1 }) else { return nil }
    self.init(excludeReplies: r == 0, excludeReposts: p == 0, media: m == 1)
  }

  /// Post fields are part of the post and cost nothing more; `attachments` alone says a post has
  /// media even when the images aren't loaded.
  static let postFields = ["created_at", "author_id", "public_metrics", "referenced_tweets", "entities", "note_tweet", "attachments"]
  static let mediaFields = ["type", "url", "preview_image_url", "width", "height", "alt_text"]

  /// At most `XFeedPace.maxResults` posts newer than `sinceID`, newest first. Authors aren't expanded:
  /// an expanded user is a $0.010 user read every UTC day it appears, so they are looked up once
  /// and kept (see `XAuthors`).
  public func timelineURL(userID: String, sinceID: String?, maxResults: Int = XFeedPace.maxResults) -> URL {
    var c = URLComponents(string: "https://api.x.com/2/users/\(userID)/timelines/reverse_chronological")!
    var items = [URLQueryItem(name: "max_results", value: "\(min(max(maxResults, 1), 100))")]
    if let sinceID, !sinceID.isEmpty { items.append(URLQueryItem(name: "since_id", value: sinceID)) }
    let exclude = (excludeReplies ? ["replies"] : []) + (excludeReposts ? ["retweets"] : [])
    if !exclude.isEmpty { items.append(URLQueryItem(name: "exclude", value: exclude.joined(separator: ","))) }
    items.append(URLQueryItem(name: "tweet.fields", value: Self.postFields.joined(separator: ",")))
    if media {
      items.append(URLQueryItem(name: "expansions", value: "attachments.media_keys"))
      items.append(URLQueryItem(name: "media.fields", value: Self.mediaFields.joined(separator: ",")))
    }
    c.queryItems = items
    return c.url!
  }
}

public enum XAPI {
  public static let meURL = URL(string: "https://api.x.com/2/users/me")!
  /// The most ids one users lookup takes.
  public static let usersLimit = 100

  /// Names, handles and pictures of up to 100 authors in one request.
  public static func usersURL(ids: [String]) -> URL? {
    let ids = Array(ids.prefix(usersLimit))
    guard !ids.isEmpty else { return nil }
    var c = URLComponents(string: "https://api.x.com/2/users")!
    c.queryItems = [URLQueryItem(name: "ids", value: ids.joined(separator: ",")),
                    URLQueryItem(name: "user.fields", value: "profile_image_url")]
    return c.url
  }
}

// MARK: - Posts

public struct XAuthor: Codable, Equatable, Sendable {
  public var id: String
  public var name: String
  public var username: String
  /// X's 48 × 48 picture on its image CDN.
  public var imageURL: URL?
  /// When it was read; an author that X didn't return keeps empty names, so it isn't asked for again soon.
  public var fetched: Date

  public init(id: String, name: String, username: String, imageURL: URL? = nil, fetched: Date) {
    self.id = id
    self.name = name
    self.username = username
    self.imageURL = imageURL
    self.fetched = fetched
  }

  /// `{"data": [users…]}` from a users lookup.
  public static func parseList(_ data: Data, now: Date = Date()) -> [XAuthor]? {
    struct Response: Decodable { var data: [XUserObject]? }
    guard let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
    return (response.data ?? []).compactMap { $0.author(fetched: now) }
  }
}

public struct XMedia: Codable, Equatable, Sendable {
  public var key: String
  /// photo, video or animated_gif.
  public var type: String
  public var url: URL?
  public var previewURL: URL?
  public var width: Int?
  public var height: Int?
  public var altText: String?

  public init(key: String, type: String, url: URL? = nil, previewURL: URL? = nil, width: Int? = nil, height: Int? = nil, altText: String? = nil) {
    self.key = key
    self.type = type
    self.url = url
    self.previewURL = previewURL
    self.width = width
    self.height = height
    self.altText = altText
  }

  public var isVideo: Bool { type == "video" || type == "animated_gif" }

  /// A small picture for the widget: photos at X's "small" size, videos by their preview frame.
  public var thumbnailURL: URL? {
    guard let base = isVideo ? previewURL ?? url : url ?? previewURL else { return nil }
    guard base.host == "pbs.twimg.com", base.path.hasPrefix("/media/"),
          var c = URLComponents(url: base, resolvingAgainstBaseURL: false), c.query == nil else { return base }
    c.queryItems = [URLQueryItem(name: "name", value: "small")]
    return c.url ?? base
  }
}

public struct XPost: Codable, Equatable, Identifiable, Sendable {
  public enum Kind: String, Codable, Sendable { case post, reply, repost, quote }

  public var id: String
  public var authorID: String
  /// Ready to show: entities decoded, links shortened to how X shows them, media links left out.
  public var text: String
  public var created: Date?
  public var kind: Kind
  /// For a repost, the handle of the account whose post it is.
  public var repostOf: String?
  public var replies: Int?
  public var reposts: Int?
  public var likes: Int?
  /// The post's media, when the images were asked for.
  public var media: [XMedia]
  /// Pictures and videos on the post, asked for or not.
  public var mediaCount: Int

  public init(id: String, authorID: String, text: String, created: Date? = nil, kind: Kind = .post, repostOf: String? = nil,
              replies: Int? = nil, reposts: Int? = nil, likes: Int? = nil, media: [XMedia] = [], mediaCount: Int = 0) {
    self.id = id
    self.authorID = authorID
    self.text = text
    self.created = created
    self.kind = kind
    self.repostOf = repostOf
    self.replies = replies
    self.reposts = reposts
    self.likes = likes
    self.media = media
    self.mediaCount = max(mediaCount, media.count)
  }
}

/// One home timeline response.
public struct XTimelinePage: Equatable, Sendable {
  /// Newest first, as X sends them.
  public var posts: [XPost]
  /// Authors X included (only if they were expanded).
  public var authors: [XAuthor]
  public var newestID: String?
  public var resultCount: Int
  /// More new posts than were asked for: the widget doesn't page back for them.
  public var hasMore: Bool
}

public enum XTimeline {
  /// Reads `{"data": [posts], "includes": {"users": […], "media": […]}, "meta": {…}}`. A response
  /// without new posts has only `meta`. Nil when it isn't a timeline at all.
  public static func parse(_ data: Data, now: Date = Date()) -> XTimelinePage? {
    guard let response = try? JSONDecoder().decode(TimelineResponse.self, from: data),
          response.data != nil || response.meta != nil else { return nil }
    let media = Dictionary((response.includes?.media ?? []).compactMap(\.media).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
    let posts = (response.data ?? []).compactMap { $0.post(media: media) }
    let authors = (response.includes?.users ?? []).compactMap { $0.author(fetched: now) }
    let newest = response.meta?.newest_id ?? posts.map(\.id).max(by: XFeedMerge.isOlder)
    return XTimelinePage(posts: posts, authors: authors, newestID: newest,
                         resultCount: response.meta?.result_count ?? posts.count, hasMore: response.meta?.next_token != nil)
  }

  private struct TimelineResponse: Decodable {
    var data: [PostObject]?
    var includes: Includes?
    var meta: Meta?
  }

  private struct Includes: Decodable {
    var users: [XUserObject]?
    var media: [MediaObject]?
  }

  private struct Meta: Decodable {
    var newest_id: String?
    var oldest_id: String?
    var result_count: Int?
    var next_token: String?
  }

  private struct URLEntity: Decodable {
    var url: String?
    var display_url: String?
    var expanded_url: String?
    var media_key: String?
  }

  private struct Entities: Decodable { var urls: [URLEntity]? }

  private struct PostObject: Decodable {
    struct Metrics: Decodable {
      var reply_count: Int?
      var retweet_count: Int?
      var like_count: Int?
      var quote_count: Int?
    }
    struct Reference: Decodable {
      var type: String?
      var id: String?
    }
    struct Attachments: Decodable { var media_keys: [String]? }
    struct NoteTweet: Decodable {
      var text: String?
      var entities: Entities?
    }

    var id: String?
    var text: String?
    var author_id: String?
    var created_at: String?
    var public_metrics: Metrics?
    var referenced_tweets: [Reference]?
    var entities: Entities?
    var note_tweet: NoteTweet?
    var attachments: Attachments?

    func post(media: [String: XMedia]) -> XPost? {
      guard let id, !id.isEmpty else { return nil }
      // Long posts come cut short in `text`, whole in `note_tweet`.
      let long = note_tweet?.text.flatMap { $0.isEmpty ? nil : $0 }
      let raw = long ?? text ?? ""
      let links = ((long != nil ? note_tweet?.entities?.urls : nil) ?? entities?.urls ?? []).compactMap { e -> XText.Link? in
        guard let url = e.url, !url.isEmpty else { return nil }
        let isMedia = e.media_key != nil || (e.display_url ?? "").hasPrefix("pic.x.com") || (e.display_url ?? "").hasPrefix("pic.twitter.com")
        return XText.Link(url: url, display: isMedia ? nil : e.display_url ?? e.expanded_url)
      }
      let types = Set((referenced_tweets ?? []).compactMap(\.type))
      var kind = XPost.Kind.post
      if types.contains("retweeted") { kind = .repost } else if types.contains("replied_to") { kind = .reply } else if types.contains("quoted") { kind = .quote }
      var shown = XText.clean(raw, links: links)
      var repostOf: String?
      if kind == .repost, let split = XText.splitRepost(shown) {
        repostOf = split.handle
        shown = split.text
      }
      let keys = attachments?.media_keys ?? []
      return XPost(id: id, authorID: author_id ?? "", text: shown, created: created_at.flatMap(XTime.parse), kind: kind, repostOf: repostOf,
                   replies: public_metrics?.reply_count, reposts: public_metrics?.retweet_count, likes: public_metrics?.like_count,
                   media: keys.compactMap { media[$0] }, mediaCount: keys.count)
    }
  }

  private struct MediaObject: Decodable {
    var media_key: String?
    var type: String?
    var url: String?
    var preview_image_url: String?
    var width: Int?
    var height: Int?
    var alt_text: String?

    var media: XMedia? {
      guard let key = media_key, !key.isEmpty else { return nil }
      return XMedia(key: key, type: type ?? "photo", url: url.flatMap(URL.init(string:)), previewURL: preview_image_url.flatMap(URL.init(string:)),
                    width: width, height: height, altText: alt_text.map(XText.decodeEntities))
    }
  }
}

/// A user object as X sends it, in a lookup, /2/users/me or `includes.users`.
struct XUserObject: Decodable {
  var id: String?
  var name: String?
  var username: String?
  var profile_image_url: String?

  func author(fetched: Date) -> XAuthor? {
    guard let id, !id.isEmpty else { return nil }
    return XAuthor(id: id, name: name.map(XText.decodeEntities) ?? "", username: username ?? "",
                   imageURL: profile_image_url.flatMap(URL.init(string:)), fetched: fetched)
  }
}

public enum XText {
  public struct Link: Equatable, Sendable {
    /// The t.co address in the text.
    public var url: String
    /// What X shows instead, or nil to leave the link out (it points at the post's own media).
    public var display: String?

    public init(url: String, display: String?) {
      self.url = url
      self.display = display
    }
  }

  /// Post text as it is shown: t.co links become what they point to, a link to the post's own
  /// pictures goes, HTML entities are decoded, and line breaks stay.
  public static func clean(_ text: String, links: [Link]) -> String {
    var s = text
    for link in links {
      s = s.replacingOccurrences(of: link.url, with: link.display ?? "")
    }
    s = decodeEntities(s)
    // Removing a trailing media link leaves the space before it.
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// "RT @handle: text" as the handle and the text.
  public static func splitRepost(_ text: String) -> (handle: String, text: String)? {
    guard text.hasPrefix("RT @"), let colon = text.range(of: ": ") else { return nil }
    let handle = String(text[text.index(text.startIndex, offsetBy: 4) ..< colon.lowerBound])
    guard !handle.isEmpty, !handle.contains(" ") else { return nil }
    return (handle, String(text[colon.upperBound...]))
  }

  private static let named: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}"]

  /// `&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;`, `&nbsp;` and numeric references (`&#39;`, `&#x1F600;`).
  /// Anything else is left as it is.
  public static func decodeEntities(_ text: String) -> String {
    guard text.contains("&") else { return text }
    var out = ""
    out.reserveCapacity(text.count)
    var i = text.startIndex
    while i < text.endIndex {
      guard text[i] == "&", let semicolon = text[i...].prefix(12).firstIndex(of: ";") else {
        out.append(text[i])
        i = text.index(after: i)
        continue
      }
      let name = String(text[text.index(after: i) ..< semicolon])
      if let value = named[name] ?? numeric(name) {
        out += value
        i = text.index(after: semicolon)
      } else {
        out.append(text[i])
        i = text.index(after: i)
      }
    }
    return out
  }

  private static func numeric(_ name: String) -> String? {
    guard name.hasPrefix("#") else { return nil }
    let digits = name.dropFirst()
    let value = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits, radix: 10)
    return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
  }
}

public enum XTime {
  private static let withFraction: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
  }()

  private static let plain: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f
  }()

  /// `2026-12-15T09:30:00.000Z`.
  public static func parse(_ s: String) -> Date? { withFraction.date(from: s) ?? plain.date(from: s) }

  /// How long ago, in the largest whole unit up to days: (0, .minute) is "just now".
  public enum Unit: Sendable { case minute, hour, day }
  public static func ago(_ date: Date, now: Date) -> (value: Int, unit: Unit)? {
    let seconds = max(0, now.timeIntervalSince(date))
    if seconds < 3600 { return (Int(seconds / 60), .minute) }
    if seconds < 86400 { return (Int(seconds / 3600), .hour) }
    if seconds < 7 * 86400 { return (Int(seconds / 86400), .day) }
    return nil
  }
}

// MARK: - The feed

public enum XFeedMerge {
  /// Posts kept in memory and in the cache file for each feed.
  public static let limit = 50

  /// Post ids are numbers that grow with time, too long for an Int64 to be safe with every future id.
  public static func isOlder(_ a: String, _ b: String) -> Bool {
    a.count != b.count ? a.count < b.count : a < b
  }

  /// New posts in front of the ones already shown, newest first, without repeats (a post read again
  /// replaces its older copy, with fresher counts), at most `limit`.
  public static func merge(_ new: [XPost], into old: [XPost], limit: Int = limit) -> [XPost] {
    var seen = Set<String>()
    let all = (new + old).filter { seen.insert($0.id).inserted }
    return Array(all.sorted { isOlder($1.id, $0.id) }.prefix(max(limit, 0)))
  }

  /// The `since_id` for the next read: the newest post seen so far.
  public static func sinceID(_ current: String?, after page: XTimelinePage) -> String? {
    guard let newest = page.newestID, !newest.isEmpty else { return current }
    guard let current, !current.isEmpty else { return newest }
    return isOlder(current, newest) ? newest : current
  }
}

/// Authors are read once and kept, instead of expanding them on every read.
public enum XAuthors {
  /// Names and pictures are read again after this, should they have changed.
  public static let refreshAfter: TimeInterval = 30 * 86400
  /// Authors kept besides those of the posts shown.
  public static let keep = 300

  /// Authors of `posts` that aren't known or are old, without repeats, at most one lookup's worth.
  public static func missing(for posts: [XPost], known: [String: XAuthor], now: Date) -> [String] {
    var seen = Set<String>()
    var ids: [String] = []
    for post in posts where !post.authorID.isEmpty && seen.insert(post.authorID).inserted {
      if let author = known[post.authorID], now.timeIntervalSince(author.fetched) < refreshAfter { continue }
      ids.append(post.authorID)
    }
    return Array(ids.prefix(XAPI.usersLimit))
  }

  /// Authors asked for that X didn't return (suspended, deleted), so they aren't asked for again soon.
  public static func placeholders(asked: [String], got: [XAuthor], now: Date) -> [XAuthor] {
    let returned = Set(got.map(\.id))
    return asked.filter { !returned.contains($0) }.map { XAuthor(id: $0, name: "", username: "", fetched: now) }
  }

  /// The authors of the posts, plus the most recently read others up to `keep`.
  public static func pruned(_ authors: [String: XAuthor], posts: [XPost], keep: Int = keep) -> [String: XAuthor] {
    let needed = Set(posts.map(\.authorID))
    let others = authors.values.filter { !needed.contains($0.id) }.sorted { $0.fetched > $1.fetched }.prefix(keep)
    var out = authors.filter { needed.contains($0.key) }
    for author in others { out[author.id] = author }
    return out
  }
}

/// What has been read today, as X bills it: each post, user or media object once per UTC day.
public struct XUsageDay: Codable, Equatable, Sendable {
  public static let postPrice = 0.005
  public static let userPrice = 0.010
  public static let mediaPrice = 0.005

  /// `yyyy-MM-dd` in UTC.
  public var day: String
  public var posts: Set<String> = []
  public var users: Set<String> = []
  public var media: Set<String> = []

  public init(day: String) { self.day = day }
  public init(at now: Date) { day = Self.day(of: now) }

  public static func day(of date: Date) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }

  /// The start of the next UTC day.
  public static func nextDay(after date: Date) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let start = calendar.startOfDay(for: date)
    return calendar.date(byAdding: .day, value: 1, to: start) ?? date.addingTimeInterval(86400)
  }

  /// Counts what a response brought; a new UTC day starts from nothing.
  public mutating func record(posts: [String] = [], users: [String] = [], media: [String] = [], at now: Date) {
    let today = Self.day(of: now)
    if today != day { self = XUsageDay(day: today) }
    self.posts.formUnion(posts)
    self.users.formUnion(users)
    self.media.formUnion(media)
  }

  /// Today's counts; zero once the day the counts are from is over.
  public func counts(at now: Date) -> (posts: Int, users: Int, media: Int) {
    Self.day(of: now) == day ? (posts.count, users.count, media.count) : (0, 0, 0)
  }

  /// About what today's reads cost, in US dollars.
  public func cost(at now: Date) -> Double {
    let c = counts(at: now)
    return Double(c.posts) * Self.postPrice + Double(c.users) * Self.userPrice + Double(c.media) * Self.mediaPrice
  }
}

// MARK: - Errors and pace

public enum XAPIError: Error, Equatable, Sendable {
  case notConnected
  /// Refused even after a refresh: the user has to connect again.
  case unauthorized
  /// The prepaid balance is used up (402 `credits-depleted`).
  case outOfCredits
  /// The spending limit or the monthly cap is reached (429 `usage-capped`).
  case spendingCapped
  case rateLimited(until: Date)
  /// 403: a missing scope, an app without access to the endpoint, or a protected account.
  case forbidden(String?)
  case offline
  case server(status: Int, message: String?)

  /// Nil for a success. `headers` are matched without regard to case.
  public static func classify(status: Int, body: Data?, headers: [String: String] = [:], now: Date = Date()) -> XAPIError? {
    guard !(200 ..< 300).contains(status) else { return nil }
    let problem = Problem(body)
    // The problem type names the cause even if the status ever changes.
    if problem.type.hasSuffix("credits-depleted") || problem.title == "CreditsDepleted" || status == 402 { return .outOfCredits }
    if problem.type.hasSuffix("usage-capped") || problem.title == "UsageCapExceeded" { return .spendingCapped }
    func header(_ name: String) -> String? { headers.first { $0.key.lowercased() == name }?.value }
    switch status {
    case 401: return .unauthorized
    case 403: return .forbidden(problem.detail)
    case 429: return .rateLimited(until: rateLimitEnd(reset: header("x-rate-limit-reset"), retryAfter: header("retry-after"), now: now))
    default: return .server(status: status, message: problem.detail)
    }
  }

  /// When a 429 ends: `x-rate-limit-reset` (Unix seconds), else `retry-after` (seconds), else 15
  /// minutes; never less than 5 seconds or more than a day away.
  public static func rateLimitEnd(reset: String?, retryAfter: String?, now: Date) -> Date {
    func clamp(_ date: Date) -> Date { min(max(date, now.addingTimeInterval(5)), now.addingTimeInterval(86400)) }
    if let reset = reset.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), reset > now.timeIntervalSince1970 {
      return clamp(Date(timeIntervalSince1970: reset))
    }
    if let seconds = retryAfter.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), seconds >= 0 {
      return clamp(now.addingTimeInterval(seconds))
    }
    return clamp(now.addingTimeInterval(15 * 60))
  }

  /// RFC 7807 problem details, or the older `{"errors": [{"message": …}]}`.
  struct Problem {
    var type = ""
    var title = ""
    var detail: String?

    init(_ body: Data?) {
      guard let body, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return }
      type = json["type"] as? String ?? ""
      title = json["title"] as? String ?? ""
      detail = json["detail"] as? String
      if let first = (json["errors"] as? [[String: Any]])?.first {
        if type.isEmpty { type = first["type"] as? String ?? "" }
        if title.isEmpty { title = first["title"] as? String ?? "" }
        detail = detail ?? first["detail"] as? String ?? first["message"] as? String
      }
    }
  }
}

public enum XFeedPace {
  /// Posts asked for in one read: a read pays for at most this many.
  public static let maxResults = 10
  /// A tap on the widget reads again at most this often.
  public static let manualGap: TimeInterval = 60
  /// Failures wait twice as long each time, from a minute up to this.
  public static let longestBackoff: TimeInterval = 30 * 60

  public static func backoff(failures: Int) -> TimeInterval {
    min(60 * pow(2, Double(min(max(failures, 1), 10) - 1)), longestBackoff)
  }

  /// The most posts a widget on screen all day can be charged for at `interval`.
  public static func postsPerDay(interval: XFeedInterval) -> Int {
    (24 * 60 / interval.rawValue) * maxResults
  }
}

/// When a feed reads next, and why it has stopped.
public struct XFeedSchedule: Codable, Equatable, Sendable {
  public enum Halt: Codable, Equatable, Sendable {
    /// Until a tap or the next UTC day, given as `yyyy-MM-dd`.
    case outOfCredits(day: String)
    case spendingCapped(day: String)
    /// Until the user connects again.
    case reconnect
  }

  public var lastSuccess: Date?
  public var lastAttempt: Date?
  public var failures = 0
  /// No read before this: a back-off or a rate limit.
  public var waitUntil: Date?
  /// Set by a rate limit, so the widget can say so.
  public var rateLimited = false
  public var halt: Halt?

  public init() {}

  /// When the next read is due, or nil while stopped.
  public func nextRead(interval: TimeInterval, now: Date) -> Date? {
    guard halt == nil else { return nil }
    let regular = lastSuccess.map { $0.addingTimeInterval(interval) } ?? now
    return max(regular, waitUntil ?? .distantPast)
  }

  public func isDue(interval: TimeInterval, now: Date) -> Bool {
    nextRead(interval: interval, now: now).map { $0 <= now } ?? false
  }

  /// A tap reads now at most once a minute, not during a rate limit, and not without a sign-in.
  public func canReadNow(now: Date) -> Bool {
    guard halt != .reconnect else { return false }
    if rateLimited, let waitUntil, waitUntil > now { return false }
    return lastAttempt.map { now.timeIntervalSince($0) >= XFeedPace.manualGap } ?? true
  }

  /// When a tap may read again.
  public func nextManualRead(now: Date) -> Date {
    var at = lastAttempt.map { $0.addingTimeInterval(XFeedPace.manualGap) } ?? now
    if rateLimited, let waitUntil { at = max(at, waitUntil) }
    return max(at, now)
  }

  public mutating func attempted(at now: Date) { lastAttempt = now }

  public mutating func succeeded(at now: Date) {
    lastSuccess = now
    failures = 0
    waitUntil = nil
    rateLimited = false
    halt = nil
  }

  public mutating func failed(_ error: XAPIError, at now: Date) {
    let today = XUsageDay.day(of: now)
    switch error {
    case .outOfCredits: halt = .outOfCredits(day: today)
    case .spendingCapped: halt = .spendingCapped(day: today)
    case .unauthorized, .notConnected: halt = .reconnect
    case let .rateLimited(until):
      waitUntil = until
      rateLimited = true
    case .forbidden:
      // Won't fix itself in a minute; settings on X have to change.
      failures += 1
      waitUntil = now.addingTimeInterval(max(XFeedPace.backoff(failures: failures), 15 * 60))
      rateLimited = false
    case .offline, .server:
      failures += 1
      waitUntil = now.addingTimeInterval(XFeedPace.backoff(failures: failures))
      rateLimited = false
    }
  }

  /// Lifts a stop for credits or the spending limit once a new UTC day has begun.
  public mutating func dayTurned(now: Date) {
    let today = XUsageDay.day(of: now)
    switch halt {
    case let .outOfCredits(day) where day != today, let .spendingCapped(day) where day != today:
      halt = nil
      failures = 0
      waitUntil = nil
    default: break
    }
  }

  /// A tap on a stopped widget: try again (a sign-in can't be fixed by trying again).
  public mutating func retry() {
    guard halt != .reconnect else { return }
    halt = nil
    failures = 0
    if !rateLimited { waitUntil = nil }
  }

  /// After connecting again.
  public mutating func signedIn() {
    if halt == .reconnect { halt = nil }
    failures = 0
    waitUntil = nil
    rateLimited = false
  }
}

/// The posts, authors and usage kept in a small file, so a relaunch shows the feed without paying for it again.
public struct XFeedCache: Codable, Equatable, Sendable {
  public struct Feed: Codable, Equatable, Sendable {
    public var posts: [XPost]
    public var sinceID: String?
    public var schedule: XFeedSchedule

    public init(posts: [XPost] = [], sinceID: String? = nil, schedule: XFeedSchedule = XFeedSchedule()) {
      self.posts = posts
      self.sinceID = sinceID
      self.schedule = schedule
    }
  }

  public static let version = 1

  public var version = Self.version
  /// Whose feed it is; another account starts afresh.
  public var accountID: String?
  /// By `XFeedRequest.key`.
  public var feeds: [String: Feed] = [:]
  public var authors: [XAuthor] = []
  public var usage: XUsageDay?

  public init() {}

  /// Nil for an unreadable file or one from another version.
  public static func decode(_ data: Data) -> XFeedCache? {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .secondsSince1970
    guard let cache = try? decoder.decode(XFeedCache.self, from: data), cache.version == version else { return nil }
    return cache
  }

  public func encoded() -> Data? {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .secondsSince1970
    return try? encoder.encode(self)
  }
}
