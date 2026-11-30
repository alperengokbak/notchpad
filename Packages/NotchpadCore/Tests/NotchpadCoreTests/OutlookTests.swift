import Foundation
import Testing
@testable import NotchpadCore

private var london: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/London")!
    return c
}

private func utc(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
}

@Test func pkceMatchesRFC7636Example() {
    // RFC 7636 appendix B: these 32 bytes give this verifier and challenge.
    let bytes: [UInt8] = [116, 24, 223, 180, 151, 153, 224, 37, 79, 250, 96, 125, 216, 173, 187, 186,
                          22, 212, 37, 77, 105, 214, 191, 240, 91, 88, 5, 88, 83, 132, 141, 121]
    let p = Outlook.makePKCE(bytes: bytes)
    #expect(p.verifier == "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
    #expect(p.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
}

@Test func pkceIsRandomByDefault() {
    #expect(Outlook.makePKCE() != Outlook.makePKCE())
}

@Test func authorizeURLCarriesClientScopesAndChallenge() {
    let p = Outlook.makePKCE(bytes: Array(repeating: 1, count: 32))
    let url = Outlook.authorizeURL(clientID: "abc", pkce: p, state: "s1")
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
    func v(_ n: String) -> String? { items.first { $0.name == n }?.value }
    #expect(url.host == "login.microsoftonline.com")
    #expect(url.path == "/common/oauth2/v2.0/authorize")
    #expect(v("client_id") == "abc")
    #expect(v("redirect_uri") == "notchpad://auth")
    #expect(v("scope") == "offline_access User.Read Calendars.Read")
    #expect(v("code_challenge") == p.challenge)
    #expect(v("code_challenge_method") == "S256")
    #expect(v("state") == "s1")
}

@Test func callbackGivesCodeOnlyForTheRightState() {
    let ok = URL(string: "notchpad://auth?code=XYZ&state=s1")!
    #expect(Outlook.code(fromCallback: ok, expectedState: "s1") == .success("XYZ"))
    #expect(Outlook.code(fromCallback: ok, expectedState: "other") == .failure(.stateMismatch))
    let noCode = URL(string: "notchpad://auth?state=s1")!
    #expect(Outlook.code(fromCallback: noCode, expectedState: "s1") == .failure(.malformed))
}

@Test func callbackErrorKeepsMicrosoftsMessage() {
    let url = URL(string: "notchpad://auth?error=access_denied&error_description=Need%20admin%20approval&state=s1")!
    #expect(Outlook.code(fromCallback: url, expectedState: "s1") == .failure(.refused("Need admin approval")))
}

@Test func tokenBodiesAreFormEncoded() {
    let body = String(decoding: Outlook.refreshBody(clientID: "c", refreshToken: "a+b/c="), as: UTF8.self)
    #expect(body.contains("grant_type=refresh_token"))
    #expect(body.contains("refresh_token=a%2Bb%2Fc%3D"))
    #expect(body.contains("scope=offline_access%20User.Read%20Calendars.Read"))
    let redeem = String(decoding: Outlook.codeRedemptionBody(clientID: "c", code: "k", verifier: "v"), as: UTF8.self)
    #expect(redeem.contains("redirect_uri=notchpad%3A%2F%2Fauth"))
    #expect(redeem.contains("code_verifier=v"))
}

@Test func tokenReplyParsesTokensAndExpiry() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    let data = Data(#"{"access_token":"A","refresh_token":"R","expires_in":3600}"#.utf8)
    #expect(Outlook.parseTokenReply(data, now: now)
            == .tokens(.init(accessToken: "A", refreshToken: "R", expiresAt: now.addingTimeInterval(3540))))
}

@Test func tokenReplyInvalidGrantMeansSignInAgain() {
    let data = Data(#"{"error":"invalid_grant","error_description":"AADSTS70008: expired.\r\nTrace ID: x"}"#.utf8)
    #expect(Outlook.parseTokenReply(data, now: Date()) == .signInAgain("AADSTS70008: expired."))
    let other = Data(#"{"error":"temporarily_unavailable"}"#.utf8)
    #expect(Outlook.parseTokenReply(other, now: Date()) == .failed("temporarily_unavailable"))
}

@Test func accountNamePrefersMail() {
    #expect(Outlook.accountName(fromMe: Data(#"{"mail":"a@b.com","userPrincipalName":"x@y"}"#.utf8)) == "a@b.com")
    #expect(Outlook.accountName(fromMe: Data(#"{"mail":null,"userPrincipalName":"x@y"}"#.utf8)) == "x@y")
}

@Test func calendarViewCoversTodayInLocalTime() {
    let now = utc(2026, 7, 1, 10, 0) // BST, so London midnight is 23:00 UTC the day before
    let url = Outlook.calendarViewURL(now: now, calendar: london)
    let q = url.query!
    #expect(q.contains("startDateTime=2026-06-30T23:00:00Z"))
    #expect(q.contains("endDateTime=2026-07-01T23:00:00Z"))
    #expect(!q.contains(" "))
}

@Test func parsesGraphEventsAndSkipsCancelled() throws {
    let json = """
    {"value":[
     {"id":"1","subject":"Stand-up","isAllDay":false,"isCancelled":false,
      "start":{"dateTime":"2026-11-30T09:00:00.0000000","timeZone":"UTC"},
      "end":{"dateTime":"2026-11-30T09:15:00.0000000","timeZone":"UTC"},
      "onlineMeeting":{"joinUrl":"https://teams.microsoft.com/l/meetup-join/abc"},
      "location":{"displayName":"Teams"}},
     {"id":"2","subject":"Cancelled one","isCancelled":true,
      "start":{"dateTime":"2026-11-30T10:00:00.0000000","timeZone":"UTC"},
      "end":{"dateTime":"2026-11-30T11:00:00.0000000","timeZone":"UTC"}},
     {"id":"3","subject":"  ","isAllDay":false,"onlineMeeting":null,
      "start":{"dateTime":"2026-11-30T13:00:00.0000000","timeZone":"UTC"},
      "end":{"dateTime":"2026-11-30T14:00:00.0000000","timeZone":"UTC"},
      "location":{"displayName":"Room 2"},"bodyPreview":"Join: https://zoom.us/j/123"}
    ]}
    """
    let events = try #require(Outlook.parseEvents(Data(json.utf8)))
    #expect(events.map(\.title) == ["Stand-up", "(No title)"])
    #expect(events[0].id == "outlook:1")
    #expect(events[0].start == utc(2026, 11, 30, 9, 0))
    #expect(events[0].end == utc(2026, 11, 30, 9, 15))
    #expect(events[0].isEditable == false)
    #expect(events[0].calendarID == "outlook")
    #expect(events[0].meetingURL?.host == "teams.microsoft.com")
    #expect(events[1].meetingURL?.host == "zoom.us")
    #expect(events[1].location == "Room 2")
}

@Test func parseEventsRejectsNonListReplies() {
    #expect(Outlook.parseEvents(Data(#"{"error":{"code":"InvalidAuthenticationToken"}}"#.utf8)) == nil)
}


@Test func organisationAppUsesItsOwnDirectory() {
    let p = Outlook.makePKCE(bytes: Array(repeating: 2, count: 32))
    let url = Outlook.authorizeURL(clientID: "11111111-2222-3333-4444-555555555555", tenant: "example.com", pkce: p, state: "s")
    #expect(url.path == "/example.com/oauth2/v2.0/authorize")
    #expect(Outlook.tokenURL(tenant: "example.com").path == "/example.com/oauth2/v2.0/token")
    #expect(Outlook.tokenURL().path == "/common/oauth2/v2.0/token")
}

@Test func organisationIDsAreChecked() {
    #expect(Outlook.isClientID(" 11111111-2222-3333-4444-555555555555 "))
    #expect(!Outlook.isClientID("not-an-id"))
    #expect(Outlook.tenant(from: "Example.COM ") == "example.com")
    #expect(Outlook.tenant(from: "7C4A2E10-5B3D-4F6A-9E21-0D8C6B5A4F33") == "7c4a2e10-5b3d-4f6a-9e21-0d8c6b5a4f33")
    #expect(Outlook.tenant(from: "hello") == nil)
    #expect(Outlook.tenant(from: "evil.com/../x") == nil)
    #expect(Outlook.tenant(from: ".com") == nil)
}
