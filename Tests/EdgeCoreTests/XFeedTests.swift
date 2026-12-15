import Foundation
import Testing
@testable import EdgeCore

@Suite struct XOAuthTests {
  @Test func authorizeURLCarriesPKCEScopesAndLoopbackRedirect() throws {
    let verifier = SpotifyPKCE.makeVerifier()
    let challenge = SpotifyPKCE.challenge(for: verifier)
    let url = XOAuth.authorizeURL(clientID: "client-1", challenge: challenge, state: "st")
    let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    func value(_ n: String) -> String? { items.first { $0.name == n }?.value }
    #expect(url.host == "x.com")
    #expect(url.path == "/i/oauth2/authorize")
    #expect(value("response_type") == "code")
    #expect(value("client_id") == "client-1")
    #expect(value("redirect_uri") == "http://127.0.0.1:47824/callback")
    #expect(value("scope") == "tweet.read users.read offline.access")
    #expect(value("state") == "st")
    #expect(value("code_challenge") == challenge)
    #expect(value("code_challenge_method") == "S256")
    #expect(value("client_secret") == nil)
    #expect(url.absoluteString.contains("redirect_uri=http%3A%2F%2F127.0.0.1%3A47824%2Fcallback"))
    #expect(url.absoluteString.contains("scope=tweet.read%20users.read%20offline.access"))
  }

  @Test func redirectMatchesThePort() {
    #expect(XOAuth.redirectURI == "http://127.0.0.1:\(XOAuth.port)/callback")
    #expect(XOAuth.redirectURI == SpotifyOAuth.redirectURI(port: XOAuth.port))
  }

  @Test func tokenBodiesAreFormEncodedWithTheClientID() {
    let exchange = String(decoding: XOAuth.tokenRequestBody(code: "a+b", verifier: "v~1", clientID: "id"), as: UTF8.self)
    #expect(exchange == "grant_type=authorization_code&code=a%2Bb&redirect_uri=http%3A%2F%2F127.0.0.1%3A47824%2Fcallback&client_id=id&code_verifier=v~1")
    let refresh = String(decoding: XOAuth.refreshRequestBody(refreshToken: "r=1", clientID: "id"), as: UTF8.self)
    #expect(refresh == "grant_type=refresh_token&refresh_token=r%3D1&client_id=id")
    let revoke = String(decoding: XOAuth.revokeRequestBody(token: "t", clientID: "id"), as: UTF8.self)
    #expect(revoke == "token=t&token_type_hint=refresh_token&client_id=id")
  }

  @Test func callbackIsCheckedAgainstTheState() {
    #expect(SpotifyOAuth.parseCallback(target: "/callback?state=s1&code=abc", expectedState: "s1") == .success("abc"))
    #expect(SpotifyOAuth.parseCallback(target: "/callback?state=s2&code=abc", expectedState: "s1") == .failure(.stateMismatch))
    #expect(SpotifyOAuth.parseCallback(target: "/callback?state=s1&error=access_denied", expectedState: "s1") == .failure(.denied))
  }

  @Test func tokenResponseParsesAndRefreshReplacesBoth() throws {
    let now = Date(timeIntervalSince1970: 1_000_000)
    let first = Data(#"{"token_type":"bearer","expires_in":7200,"access_token":"A1","scope":"tweet.read users.read offline.access","refresh_token":"R1"}"#.utf8)
    let token = try XToken.parse(first, now: now)
    #expect(token.access == "A1")
    #expect(token.refresh == "R1")
    #expect(token.expires == now.addingTimeInterval(7200))
    #expect(!token.needsRefresh(at: now))
    #expect(token.needsRefresh(at: now.addingTimeInterval(7150)))
    let second = Data(#"{"token_type":"bearer","expires_in":7200,"access_token":"A2","refresh_token":"R2"}"#.utf8)
    let fresh = try XToken.parse(second, now: now, previous: token)
    #expect(fresh.refresh == "R2")
    #expect(fresh.scope == token.scope)
  }

  @Test func signInGoneOnlyForARefusedGrant() {
    let invalid = Data(#"{"error":"invalid_request","error_description":"Value passed for the token was invalid."}"#.utf8)
    #expect(XOAuth.isSignInGone(status: 400, body: invalid))
    #expect(XOAuth.isSignInGone(status: 400, body: Data(#"{"error":"invalid_grant"}"#.utf8)))
    #expect(XOAuth.isSignInGone(status: 401, body: nil))
    #expect(!XOAuth.isSignInGone(status: 500, body: invalid))
    #expect(!XOAuth.isSignInGone(status: 429, body: nil))
    #expect(!XOAuth.isSignInGone(status: 400, body: Data(#"{"error":"temporarily_unavailable"}"#.utf8)))
  }

  @Test func accountFromUsersMe() {
    let data = Data(#"{"data":{"id":"1000000000000000001","name":"Sample &amp; Co","username":"sample_user"}}"#.utf8)
    #expect(XAccount.parse(data) == XAccount(id: "1000000000000000001", username: "sample_user", name: "Sample & Co"))
    #expect(XAccount.parse(Data(#"{"errors":[{"message":"nope"}]}"#.utf8)) == nil)
  }
}

@Suite struct XTimelineTests {
  /// Shaped like the examples on docs.x.com, with made-up accounts.
  static let sample = Data("""
  {
    "data": [
      {
        "id": "1800000000000000300",
        "text": "Fish &amp; chips &lt;3\\nSecond line https://t.co/link1 https://t.co/pic1",
        "author_id": "2001",
        "created_at": "2026-12-15T09:30:00.000Z",
        "edit_history_tweet_ids": ["1800000000000000300"],
        "public_metrics": {"retweet_count": 3, "reply_count": 2, "like_count": 41, "quote_count": 1, "bookmark_count": 0, "impression_count": 900},
        "attachments": {"media_keys": ["3_1800000000000000301", "3_1800000000000000302"]},
        "entities": {"urls": [
          {"start": 36, "end": 59, "url": "https://t.co/link1", "expanded_url": "https://example.com/article", "display_url": "example.com/article"},
          {"start": 60, "end": 83, "url": "https://t.co/pic1", "expanded_url": "https://x.com/example/status/1800000000000000300/photo/1", "display_url": "pic.x.com/abc", "media_key": "3_1800000000000000301"}
        ]}
      },
      {
        "id": "1800000000000000200",
        "text": "RT @other_account: A post worth passing on",
        "author_id": "2002",
        "created_at": "2026-12-15T09:00:00.000Z",
        "referenced_tweets": [{"type": "retweeted", "id": "1799999999999999999"}],
        "public_metrics": {"retweet_count": 12, "reply_count": 0, "like_count": 0, "quote_count": 0}
      },
      {
        "id": "1800000000000000100",
        "text": "@sample_user Agreed",
        "author_id": "2001",
        "created_at": "2026-12-15T08:00:00Z",
        "referenced_tweets": [{"type": "replied_to", "id": "1799999999999999000"}],
        "note_tweet": {"text": "@sample_user Agreed, and here is the whole of a long post &#x1F600;"}
      }
    ],
    "includes": {
      "users": [
        {"id": "2001", "name": "Example Author", "username": "example_author", "profile_image_url": "https://pbs.twimg.com/profile_images/1/sample_normal.jpg"},
        {"id": "2002", "name": "Second Example", "username": "second_example"}
      ],
      "media": [
        {"media_key": "3_1800000000000000301", "type": "photo", "url": "https://pbs.twimg.com/media/SAMPLE1.jpg", "width": 1200, "height": 800, "alt_text": "A plate &amp; a fork"},
        {"media_key": "3_1800000000000000302", "type": "video", "preview_image_url": "https://pbs.twimg.com/ext_tw_video_thumb/1/pu/img/SAMPLE2.jpg", "width": 1280, "height": 720}
      ]
    },
    "meta": {"newest_id": "1800000000000000300", "oldest_id": "1800000000000000100", "result_count": 3, "next_token": "7140dibdnow9c7btw4"}
  }
  """.utf8)

  @Test func decodesPostsWithTheirMediaAndAuthors() throws {
    let page = try #require(XTimeline.parse(Self.sample, now: Date(timeIntervalSince1970: 0)))
    #expect(page.posts.map(\.id) == ["1800000000000000300", "1800000000000000200", "1800000000000000100"])
    #expect(page.newestID == "1800000000000000300")
    #expect(page.resultCount == 3)
    #expect(page.hasMore)
    #expect(page.authors.map(\.username) == ["example_author", "second_example"])
    #expect(page.authors.first?.imageURL?.absoluteString == "https://pbs.twimg.com/profile_images/1/sample_normal.jpg")

    let first = page.posts[0]
    #expect(first.authorID == "2001")
    #expect(first.kind == .post)
    #expect(first.text == "Fish & chips <3\nSecond line example.com/article")
    #expect(first.created == XTime.parse("2026-12-15T09:30:00Z"))
    #expect(first.replies == 2 && first.reposts == 3 && first.likes == 41)
    #expect(first.media.map(\.key) == ["3_1800000000000000301", "3_1800000000000000302"])
    #expect(first.mediaCount == 2)
    #expect(first.media[0].altText == "A plate & a fork")
    #expect(first.media[0].thumbnailURL?.absoluteString == "https://pbs.twimg.com/media/SAMPLE1.jpg?name=small")
    #expect(first.media[1].isVideo)
    #expect(first.media[1].thumbnailURL?.absoluteString == "https://pbs.twimg.com/ext_tw_video_thumb/1/pu/img/SAMPLE2.jpg")
  }

  @Test func repostsAndRepliesAndLongPosts() throws {
    let page = try #require(XTimeline.parse(Self.sample))
    let repost = page.posts[1]
    #expect(repost.kind == .repost)
    #expect(repost.repostOf == "other_account")
    #expect(repost.text == "A post worth passing on")
    let reply = page.posts[2]
    #expect(reply.kind == .reply)
    #expect(reply.text == "@sample_user Agreed, and here is the whole of a long post 😀")
    #expect(reply.created == XTime.parse("2026-12-15T08:00:00.000Z"))
    #expect(reply.created != nil)
  }

  @Test func withoutImagesTheCountStays() throws {
    let data = Data(#"{"data":[{"id":"5","text":"Look","author_id":"1","attachments":{"media_keys":["3_9"]}}],"meta":{"result_count":1,"newest_id":"5","oldest_id":"5"}}"#.utf8)
    let post = try #require(XTimeline.parse(data)?.posts.first)
    #expect(post.media.isEmpty)
    #expect(post.mediaCount == 1)
  }

  @Test func emptyResponseHasOnlyMeta() throws {
    let page = try #require(XTimeline.parse(Data(#"{"meta":{"result_count":0}}"#.utf8)))
    #expect(page.posts.isEmpty)
    #expect(page.newestID == nil)
    #expect(!page.hasMore)
    #expect(XTimeline.parse(Data(#"{"title":"Unauthorized","type":"about:blank","status":401}"#.utf8)) == nil)
    #expect(XTimeline.parse(Data("not json".utf8)) == nil)
  }

  @Test func usersLookup() throws {
    let now = Date(timeIntervalSince1970: 100)
    let data = Data(#"{"data":[{"id":"2003","name":"Third","username":"third_example","profile_image_url":"https://pbs.twimg.com/profile_images/3/x_normal.png"}],"errors":[{"value":"2004","detail":"Could not find user with ids: [2004].","title":"Not Found Error"}]}"#.utf8)
    let authors = try #require(XAuthor.parseList(data, now: now))
    #expect(authors == [XAuthor(id: "2003", name: "Third", username: "third_example", imageURL: URL(string: "https://pbs.twimg.com/profile_images/3/x_normal.png"), fetched: now)])
    let gone = XAuthors.placeholders(asked: ["2003", "2004"], got: authors, now: now)
    #expect(gone.map(\.id) == ["2004"])
    #expect(gone[0].name.isEmpty)
    let url = try #require(XAPI.usersURL(ids: ["1", "2"]))
    #expect(url.absoluteString == "https://api.x.com/2/users?ids=1,2&user.fields=profile_image_url")
    #expect(XAPI.usersURL(ids: []) == nil)
  }
}

@Suite struct XTextTests {
  @Test func decodesEntitiesAndKeepsLineBreaks() {
    #expect(XText.decodeEntities("a &amp; b &lt;c&gt; &quot;d&quot; &#39;e&#39; &apos;f&apos;") == "a & b <c> \"d\" 'e' 'f'")
    #expect(XText.decodeEntities("one\ntwo\n\nthree") == "one\ntwo\n\nthree")
    #expect(XText.decodeEntities("&#x1F44B; &#128075;") == "👋 👋")
    #expect(XText.decodeEntities("AT&T &unknown; & alone &amp") == "AT&T &unknown; & alone &amp")
    #expect(XText.decodeEntities("&amp;amp;") == "&amp;")
  }

  @Test func linksAreShortenedAndMediaLinksGo() {
    let links = [XText.Link(url: "https://t.co/a", display: "example.com/a…"), XText.Link(url: "https://t.co/m", display: nil)]
    #expect(XText.clean("Read https://t.co/a\nnow https://t.co/m", links: links) == "Read example.com/a…\nnow")
  }

  @Test func repostPrefix() {
    let split = XText.splitRepost("RT @someone: hello: world")
    #expect(split?.handle == "someone")
    #expect(split?.text == "hello: world")
    #expect(XText.splitRepost("Not a repost") == nil)
    #expect(XText.splitRepost("RT @two words: x") == nil)
  }
}

@Suite struct XFeedMergeTests {
  private func post(_ id: String, likes: Int = 0) -> XPost { XPost(id: id, authorID: "1", text: id, likes: likes) }

  @Test func newPostsGoInFrontWithoutRepeats() {
    let old = [post("105"), post("104", likes: 1), post("103")]
    let merged = XFeedMerge.merge([post("107"), post("106"), post("104", likes: 9)], into: old)
    #expect(merged.map(\.id) == ["107", "106", "105", "104", "103"])
    #expect(merged.first { $0.id == "104" }?.likes == 9)
  }

  @Test func keepsTheNewestFifty() {
    let old = (1 ... 50).reversed().map { post("\(1000 + $0)") }
    let merged = XFeedMerge.merge((51 ... 60).reversed().map { post("\(1000 + $0)") }, into: old)
    #expect(merged.count == 50)
    #expect(merged.first?.id == "1060")
    #expect(merged.last?.id == "1011")
  }

  @Test func idsCompareAsNumbers() {
    #expect(XFeedMerge.isOlder("999", "1000"))
    #expect(XFeedMerge.isOlder("1800000000000000099", "1800000000000000100"))
    #expect(!XFeedMerge.isOlder("1000", "999"))
    #expect(XFeedMerge.merge([post("9")], into: [post("10")]).map(\.id) == ["10", "9"])
  }

  @Test func sinceIDMovesOnlyForward() {
    let empty = XTimelinePage(posts: [], authors: [], newestID: nil, resultCount: 0, hasMore: false)
    let newer = XTimelinePage(posts: [], authors: [], newestID: "200", resultCount: 1, hasMore: false)
    let older = XTimelinePage(posts: [], authors: [], newestID: "50", resultCount: 1, hasMore: false)
    #expect(XFeedMerge.sinceID(nil, after: empty) == nil)
    #expect(XFeedMerge.sinceID("100", after: empty) == "100")
    #expect(XFeedMerge.sinceID(nil, after: newer) == "200")
    #expect(XFeedMerge.sinceID("100", after: newer) == "200")
    #expect(XFeedMerge.sinceID("100", after: older) == "100")
  }

  @Test func firstReadAsksForTheNewestTenThenOnlyNewer() throws {
    let request = XFeedOptions().request
    let first = try #require(URLComponents(url: request.timelineURL(userID: "42", sinceID: nil), resolvingAgainstBaseURL: false))
    func items(_ c: URLComponents) -> [String: String] { Dictionary((c.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a }) }
    #expect(first.path == "/2/users/42/timelines/reverse_chronological")
    #expect(items(first)["max_results"] == "10")
    #expect(items(first)["since_id"] == nil)
    #expect(items(first)["exclude"] == nil)
    #expect(items(first)["expansions"] == "attachments.media_keys")
    #expect(items(first)["tweet.fields"]?.contains("public_metrics") == true)
    #expect(items(first)["tweet.fields"]?.contains("author_id") == true)
    #expect(items(first)["user.fields"] == nil)
    #expect(!(items(first)["expansions"] ?? "").contains("author_id"))

    var options = XFeedOptions()
    options.hideReplies = true
    options.hideReposts = true
    options.images = false
    let next = try #require(URLComponents(url: options.request.timelineURL(userID: "42", sinceID: "1800"), resolvingAgainstBaseURL: false))
    #expect(items(next)["since_id"] == "1800")
    #expect(items(next)["exclude"] == "replies,retweets")
    #expect(items(next)["expansions"] == nil)
    #expect(items(next)["media.fields"] == nil)
  }
}

@Suite struct XAuthorsTests {
  @Test func onlyUnknownOrOldAuthorsAreLookedUp() {
    let now = Date(timeIntervalSince1970: 100 * 86400)
    let posts = ["a", "b", "a", "c", "", "d"].enumerated().map { XPost(id: "\($0.offset)", authorID: $0.element, text: "") }
    let known = [
      "a": XAuthor(id: "a", name: "A", username: "a", fetched: now.addingTimeInterval(-86400)),
      "c": XAuthor(id: "c", name: "C", username: "c", fetched: now.addingTimeInterval(-31 * 86400)),
    ]
    #expect(XAuthors.missing(for: posts, known: known, now: now) == ["b", "c", "d"])
  }

  @Test func atMostOneLookup() {
    let posts = (0 ..< 150).map { XPost(id: "\($0)", authorID: "u\($0)", text: "") }
    #expect(XAuthors.missing(for: posts, known: [:], now: Date()).count == 100)
  }

  @Test func pruningKeepsAuthorsOfShownPosts() {
    let now = Date(timeIntervalSince1970: 1000)
    var authors: [String: XAuthor] = [:]
    for i in 0 ..< 10 { authors["u\(i)"] = XAuthor(id: "u\(i)", name: "", username: "", fetched: now.addingTimeInterval(Double(i))) }
    let pruned = XAuthors.pruned(authors, posts: [XPost(id: "1", authorID: "u0", text: "")], keep: 2)
    #expect(Set(pruned.keys) == ["u0", "u9", "u8"])
  }
}

@Suite struct XUsageDayTests {
  private let morning = XTime.parse("2026-12-15T01:00:00Z")!
  private let evening = XTime.parse("2026-12-15T23:59:59Z")!
  private let nextDay = XTime.parse("2026-12-16T00:00:00Z")!

  @Test func countsDistinctReadsPerUTCDay() {
    var usage = XUsageDay(at: morning)
    #expect(usage.day == "2026-12-15")
    usage.record(posts: ["1", "2", "3"], users: ["u1"], media: ["m1"], at: morning)
    usage.record(posts: ["2", "3", "4"], users: ["u1", "u2"], at: evening)
    let c = usage.counts(at: evening)
    #expect(c.posts == 4 && c.users == 2 && c.media == 1)
    #expect(abs(usage.cost(at: evening) - (4 * 0.005 + 2 * 0.010 + 0.005)) < 1e-9)
  }

  @Test func resetsAtUTCMidnight() {
    var usage = XUsageDay(at: morning)
    usage.record(posts: ["1", "2"], at: morning)
    #expect(usage.counts(at: nextDay).posts == 0)
    #expect(usage.cost(at: nextDay) == 0)
    usage.record(posts: ["2"], at: nextDay)
    #expect(usage.day == "2026-12-16")
    #expect(usage.counts(at: nextDay).posts == 1)
  }

  @Test func utcDayIgnoresTheLocalTimeZone() {
    #expect(XUsageDay.day(of: XTime.parse("2026-12-15T23:30:00-05:00")!) == "2026-12-16")
    #expect(XUsageDay.nextDay(after: morning) == nextDay)
    #expect(XUsageDay.nextDay(after: nextDay) == XTime.parse("2026-12-17T00:00:00Z")!)
  }

  @Test func worstCasePerDay() {
    #expect(XFeedPace.postsPerDay(interval: .fifteen) == 960)
    #expect(XFeedPace.postsPerDay(interval: .thirty) == 480)
    #expect(XFeedPace.postsPerDay(interval: .sixty) == 240)
  }
}

@Suite struct XAPIErrorTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func body(_ json: String) -> Data { Data(json.utf8) }

  @Test func successIsNoError() {
    #expect(XAPIError.classify(status: 200, body: nil) == nil)
  }

  @Test func creditsAndSpendingCapStopReading() {
    let depleted = body(#"{"type":"https://api.x.com/2/problems/credits-depleted","title":"Payment Required","detail":"Your account has no credits.","billing_url":"https://console.x.com"}"#)
    #expect(XAPIError.classify(status: 402, body: depleted) == .outOfCredits)
    #expect(XAPIError.classify(status: 402, body: nil) == .outOfCredits)
    let capped = body(#"{"type":"https://api.x.com/2/problems/usage-capped","title":"Usage Capped","detail":"Spend cap reached.","used":100,"cap":100}"#)
    #expect(XAPIError.classify(status: 429, body: capped, headers: ["x-rate-limit-reset": "\(Int(now.timeIntervalSince1970) + 60)"], now: now) == .spendingCapped)
    let legacy = body(#"{"title":"UsageCapExceeded","detail":"Usage cap exceeded: Monthly product cap","type":"https://api.twitter.com/2/problems/usage-capped"}"#)
    #expect(XAPIError.classify(status: 429, body: legacy) == .spendingCapped)
  }

  @Test func rateLimitWaitsForTheReset() {
    let limited = body(#"{"type":"https://api.x.com/2/problems/rate-limit-exceeded","title":"Too Many Requests","limit_window":"15m"}"#)
    let reset = Int(now.timeIntervalSince1970) + 600
    #expect(XAPIError.classify(status: 429, body: limited, headers: ["X-Rate-Limit-Reset": "\(reset)", "retry-after": "30"], now: now)
      == .rateLimited(until: Date(timeIntervalSince1970: TimeInterval(reset))))
    #expect(XAPIError.classify(status: 429, body: nil, headers: ["retry-after": "42"], now: now) == .rateLimited(until: now.addingTimeInterval(42)))
    #expect(XAPIError.classify(status: 429, body: nil, now: now) == .rateLimited(until: now.addingTimeInterval(900)))
    // A reset already past falls back; one far off is held to a day.
    #expect(XAPIError.rateLimitEnd(reset: "\(Int(now.timeIntervalSince1970) - 10)", retryAfter: nil, now: now) == now.addingTimeInterval(900))
    #expect(XAPIError.rateLimitEnd(reset: "\(Int(now.timeIntervalSince1970) + 999_999)", retryAfter: nil, now: now) == now.addingTimeInterval(86400))
  }

  @Test func otherStatuses() {
    #expect(XAPIError.classify(status: 401, body: body(#"{"title":"Unauthorized","type":"about:blank","status":401,"detail":"Unauthorized"}"#)) == .unauthorized)
    let scopes = body(#"{"type":"https://api.x.com/2/problems/missing-scopes","title":"Forbidden","detail":"Missing tweet.read","missing_scopes":["tweet.read"]}"#)
    #expect(XAPIError.classify(status: 403, body: scopes) == .forbidden("Missing tweet.read"))
    #expect(XAPIError.classify(status: 503, body: nil) == .server(status: 503, message: nil))
    #expect(XAPIError.classify(status: 400, body: body(#"{"errors":[{"message":"Invalid since_id"}],"title":"Invalid Request"}"#))
      == .server(status: 400, message: "Invalid since_id"))
  }
}

@Suite struct XFeedScheduleTests {
  private let start = XTime.parse("2026-12-15T10:00:00Z")!
  private let interval = XFeedInterval.fifteen.seconds

  @Test func readsAtTheIntervalAfterASuccess() {
    var s = XFeedSchedule()
    #expect(s.isDue(interval: interval, now: start))
    s.attempted(at: start)
    s.succeeded(at: start)
    #expect(!s.isDue(interval: interval, now: start.addingTimeInterval(899)))
    #expect(s.isDue(interval: interval, now: start.addingTimeInterval(900)))
  }

  @Test func networkFailuresBackOff() {
    #expect(XFeedPace.backoff(failures: 1) == 60)
    #expect(XFeedPace.backoff(failures: 2) == 120)
    #expect(XFeedPace.backoff(failures: 3) == 240)
    #expect(XFeedPace.backoff(failures: 9) == 1800)
    var s = XFeedSchedule()
    s.succeeded(at: start)
    let t = start.addingTimeInterval(900)
    s.failed(.offline, at: t)
    #expect(s.nextRead(interval: interval, now: t) == t.addingTimeInterval(60))
    s.failed(.server(status: 503, message: nil), at: t)
    #expect(s.nextRead(interval: interval, now: t) == t.addingTimeInterval(120))
    s.succeeded(at: t)
    #expect(s.failures == 0)
    #expect(s.nextRead(interval: interval, now: t) == t.addingTimeInterval(900))
  }

  @Test func rateLimitWaitsAndBlocksTaps() {
    var s = XFeedSchedule()
    s.attempted(at: start)
    s.failed(.rateLimited(until: start.addingTimeInterval(600)), at: start)
    #expect(s.nextRead(interval: interval, now: start) == start.addingTimeInterval(600))
    #expect(!s.canReadNow(now: start.addingTimeInterval(120)))
    #expect(s.nextManualRead(now: start.addingTimeInterval(120)) == start.addingTimeInterval(600))
    #expect(s.canReadNow(now: start.addingTimeInterval(600)))
  }

  @Test func outOfCreditsStopsUntilATapOrTheNextUTCDay() {
    var s = XFeedSchedule()
    s.failed(.outOfCredits, at: start)
    #expect(s.halt == .outOfCredits(day: "2026-12-15"))
    #expect(s.nextRead(interval: interval, now: start.addingTimeInterval(86400)) == nil)
    s.dayTurned(now: XTime.parse("2026-12-15T23:59:00Z")!)
    #expect(s.halt != nil)
    s.dayTurned(now: XTime.parse("2026-12-16T00:00:01Z")!)
    #expect(s.halt == nil)

    s.failed(.spendingCapped, at: start)
    #expect(s.halt == .spendingCapped(day: "2026-12-15"))
    s.retry()
    #expect(s.halt == nil)
    #expect(s.isDue(interval: interval, now: start))
  }

  @Test func unauthorizedWaitsForANewSignIn() {
    var s = XFeedSchedule()
    s.failed(.unauthorized, at: start)
    #expect(s.halt == .reconnect)
    s.retry()
    #expect(s.halt == .reconnect)
    s.dayTurned(now: start.addingTimeInterval(2 * 86400))
    #expect(s.halt == .reconnect)
    #expect(!s.canReadNow(now: start.addingTimeInterval(3600)))
    s.signedIn()
    #expect(s.halt == nil)
  }

  @Test func tapsAtMostOnceAMinute() {
    var s = XFeedSchedule()
    #expect(s.canReadNow(now: start))
    s.attempted(at: start)
    s.succeeded(at: start)
    #expect(!s.canReadNow(now: start.addingTimeInterval(59)))
    #expect(s.nextManualRead(now: start.addingTimeInterval(30)) == start.addingTimeInterval(60))
    #expect(s.canReadNow(now: start.addingTimeInterval(60)))
  }

  @Test func forbiddenWaitsAtLeastFifteenMinutes() {
    var s = XFeedSchedule()
    s.failed(.forbidden(nil), at: start)
    #expect(s.nextRead(interval: interval, now: start) == start.addingTimeInterval(900))
  }
}

@Suite struct XFeedOptionsTests {
  @Test func defaults() {
    let o = XFeedOptions()
    #expect(!o.hideReplies && !o.hideReposts && o.images)
    #expect(o.interval == .fifteen)
    #expect(o.request == XFeedRequest(excludeReplies: false, excludeReposts: false, media: true))
  }

  @Test func decodesLeniently() throws {
    let decoded = try JSONDecoder().decode(XFeedOptions.self, from: Data(#"{"hideReplies":true,"interval":30,"images":"yes","future":1}"#.utf8))
    #expect(decoded.hideReplies)
    #expect(!decoded.hideReposts)
    #expect(decoded.images)
    #expect(decoded.interval == .thirty)
    #expect(try JSONDecoder().decode(XFeedOptions.self, from: Data("{}".utf8)) == XFeedOptions())
    #expect(try JSONDecoder().decode(XFeedOptions.self, from: Data(#"{"interval":"soon"}"#.utf8)).interval == .fifteen)
  }

  @Test func oddIntervalsGoToTheNearest() throws {
    #expect(XFeedInterval.nearest(1) == .fifteen)
    #expect(XFeedInterval.nearest(20) == .fifteen)
    #expect(XFeedInterval.nearest(45) == .sixty)
    #expect(XFeedInterval.nearest(1000) == .sixty)
    #expect(try JSONDecoder().decode(XFeedOptions.self, from: Data(#"{"interval":5}"#.utf8)).interval == .fifteen)
  }

  @Test func roundTripsAndSharesFeedsByRequest() throws {
    var o = XFeedOptions()
    o.hideReposts = true
    o.interval = .sixty
    let back = try JSONDecoder().decode(XFeedOptions.self, from: JSONEncoder().encode(o))
    #expect(back == o)
    var other = o
    other.interval = .fifteen
    // The interval doesn't change what is asked, so both widgets read one feed.
    #expect(other.request == o.request)
    other.images = false
    #expect(other.request != o.request)
  }

  @Test func requestKeysRoundTrip() {
    for r in [false, true] {
      for p in [false, true] {
        for m in [false, true] {
          let request = XFeedRequest(excludeReplies: r, excludeReposts: p, media: m)
          #expect(XFeedRequest(key: request.key) == request)
        }
      }
    }
    #expect(XFeedRequest(key: "nonsense") == nil)
  }
}

@Suite struct XFeedCacheTests {
  @Test func roundTrips() throws {
    var cache = XFeedCache()
    cache.accountID = "42"
    var schedule = XFeedSchedule()
    schedule.succeeded(at: Date(timeIntervalSince1970: 1_800_000_000))
    let media = XMedia(key: "3_1", type: "photo", url: URL(string: "https://pbs.twimg.com/media/A.jpg"))
    cache.feeds[XFeedRequest().key] = .init(posts: [XPost(id: "1", authorID: "2", text: "hi", created: Date(timeIntervalSince1970: 1_799_999_000), media: [media])],
                                            sinceID: "1", schedule: schedule)
    cache.authors = [XAuthor(id: "2", name: "Two", username: "two", fetched: Date(timeIntervalSince1970: 1_700_000_000))]
    var usage = XUsageDay(day: "2026-12-15")
    usage.record(posts: ["1"], at: XTime.parse("2026-12-15T12:00:00Z")!)
    cache.usage = usage
    let data = try #require(cache.encoded())
    #expect(XFeedCache.decode(data) == cache)
    #expect(XFeedCache.decode(Data(#"{"version":99}"#.utf8)) == nil)
  }
}
