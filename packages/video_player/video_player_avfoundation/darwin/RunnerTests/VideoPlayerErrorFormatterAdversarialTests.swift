// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import Foundation
import Testing

@testable import video_player_avfoundation

@MainActor struct VideoPlayerErrorFormatterAdversarialTests {

  @Test func walksUnderlyingErrorChainsDeeperThanThreeLevels() {
    let leaf = NSError(
      domain: "org.example.LeafFault",
      code: 40,
      userInfo: [NSLocalizedDescriptionKey: "playlist has no EXT-X-TARGETDURATION"])
    let mid = NSError(
      domain: "org.example.MidFault",
      code: 30,
      userInfo: [
        NSLocalizedDescriptionKey: "segment parser failed",
        NSUnderlyingErrorKey: leaf,
      ])
    let wrap = NSError(
      domain: "org.example.WrapFault",
      code: 20,
      userInfo: [
        NSLocalizedDescriptionKey: "asset tracks unavailable",
        NSUnderlyingErrorKey: mid,
      ])
    let top = NSError(
      domain: "org.example.TopFault",
      code: 10,
      userInfo: [
        NSLocalizedDescriptionKey: "player item failed",
        NSUnderlyingErrorKey: wrap,
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: top, errorLogEvents: [])

    #expect(message.contains("org.example.TopFault (10)"))
    #expect(message.contains("underlying org.example.WrapFault (20)"))
    #expect(message.contains("underlying org.example.MidFault (30)"))
    #expect(message.contains("underlying org.example.LeafFault (40)"))
    #expect(message.contains("playlist has no EXT-X-TARGETDURATION"))
  }

  @Test func stopsWalkingMutualUnderlyingErrorCycles() {
    let first = CyclicPeerNSError(
      domain: "org.example.CyclePeerA",
      code: 1,
      userInfo: [NSLocalizedDescriptionKey: "peer-a"])
    let second = CyclicPeerNSError(
      domain: "org.example.CyclePeerB",
      code: 2,
      userInfo: [NSLocalizedDescriptionKey: "peer-b"])
    first.peer = second
    second.peer = first

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: first, errorLogEvents: [])

    #expect(message.contains("org.example.CyclePeerA (1)"))
    #expect(message.contains("underlying org.example.CyclePeerB (2)"))
    #expect(message.contains("peer-1"))
    #expect(message.contains("peer-2"))
  }

  @Test func includesSharedUnderlyingErrorOnlyOnceInDiamondGraphs() {
    let shared = NSError(
      domain: "org.example.SharedCause",
      code: 99,
      userInfo: [NSLocalizedDescriptionKey: "disk read stalled"])
    let left = NSError(
      domain: "org.example.LeftBranch",
      code: 1,
      userInfo: [
        NSLocalizedDescriptionKey: "left branch failed",
        NSUnderlyingErrorKey: shared,
      ])
    let right = NSError(
      domain: "org.example.RightBranch",
      code: 2,
      userInfo: [
        NSLocalizedDescriptionKey: "right branch failed",
        NSUnderlyingErrorKey: shared,
      ])
    let diamond = NSError(
      domain: "org.example.DiamondRoot",
      code: 0,
      userInfo: [
        NSLocalizedDescriptionKey: "both branches failed",
        NSMultipleUnderlyingErrorsKey: [left, right],
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: diamond, errorLogEvents: [])

    #expect(message.contains("underlying org.example.LeftBranch (1)"))
    #expect(message.contains("underlying org.example.RightBranch (2)"))
    #expect(message.contains("disk read stalled"))
    #expect(message.components(separatedBy: "org.example.SharedCause (99)").count == 2)
  }

  @Test func walksBothSingleAndMultipleUnderlyingErrorKeys() {
    let single = NSError(
      domain: "org.example.SingleUnderlying",
      code: 11,
      userInfo: [NSLocalizedDescriptionKey: "single underlying"])
    let multiple = NSError(
      domain: "org.example.MultipleUnderlying",
      code: 22,
      userInfo: [NSLocalizedDescriptionKey: "multiple underlying"])
    let error = NSError(
      domain: "org.example.CombinedUnderlying",
      code: 0,
      userInfo: [
        NSLocalizedDescriptionKey: "combined",
        NSUnderlyingErrorKey: single,
        NSMultipleUnderlyingErrorsKey: [multiple],
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains("underlying org.example.SingleUnderlying (11)"))
    #expect(message.contains("underlying org.example.MultipleUnderlying (22)"))
  }

  @Test func ignoresNonErrorUnderlyingUserInfoValues() {
    let error = NSError(
      domain: "org.example.BadUnderlying",
      code: 9,
      userInfo: [
        NSLocalizedDescriptionKey: "underlying value is not an error",
        NSUnderlyingErrorKey: "not-an-error",
        NSMultipleUnderlyingErrorsKey: "also-not-an-array",
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(
      message
        == "Failed to load video: org.example.BadUnderlying (9): underlying value is not an error")
  }

  @Test func omitsEmptyAndWhitespaceOnlyLocalizedStrings() {
    let error = NSError(
      domain: "org.example.BlankStrings",
      code: 42,
      userInfo: [
        NSLocalizedDescriptionKey: "",
        NSLocalizedFailureReasonErrorKey: "\n\t  ",
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message == "Failed to load video: org.example.BlankStrings (42)")
  }

  @Test func preservesUnicodeDomainsAndLocalizedFailureReasons() {
    let error = NSError(
      domain: "メディアエラー領域",
      code: -7,
      userInfo: [
        NSLocalizedDescriptionKey: "再生できません — サーバー設定を確認してください",
        NSLocalizedFailureReasonErrorKey: "Диапазон HTTP не поддерживается",
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains("メディアエラー領域 (-7)"))
    #expect(message.contains("再生できません — サーバー設定を確認してください"))
    #expect(message.contains("Диапазон HTTP не поддерживается"))
  }

  @Test func includesDefaultLocalizedDescriptionWhenUserInfoOmitsOne() {
    let error = NSError(domain: "org.example.BareFault", code: 77, userInfo: nil)

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains("org.example.BareFault (77)"))
    #expect(message.contains(error.localizedDescription))
  }

  @Test func redactsSecretsEmbeddedInLocalizedFailureReasons() {
    let secret = "failure-reason-secret"
    let error = NSError(
      domain: "org.example.ReasonSecret",
      code: 5,
      userInfo: [
        NSLocalizedDescriptionKey: "cannot open media",
        NSLocalizedFailureReasonErrorKey:
          "rejected https://media.example.net/hls/master.m3u8?Policy=\(secret)",
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains("https://media.example.net/hls/master.m3u8"))
    #expect(!message.contains(secret))
    #expect(!message.contains("Policy="))
  }

  @Test func keepsExactlyFiveErrorLogEventsAndDropsOlderOnesWhenSixArePresent() {
    let fiveEvents = (1...5).map { index in
      VideoPlayerErrorLogEvent(
        errorDomain: "org.example.Log",
        errorStatusCode: index,
        errorComment: "kept-\(index)",
        uri: nil)
    }
    let sixEvents =
      fiveEvents + [
        VideoPlayerErrorLogEvent(
          errorDomain: "org.example.Log",
          errorStatusCode: 6,
          errorComment: "kept-6",
          uri: nil)
      ]
    let sixWithOldest =
      [
        VideoPlayerErrorLogEvent(
          errorDomain: "org.example.Log",
          errorStatusCode: 0,
          errorComment: "dropped-0",
          uri: nil)
      ] + sixEvents.dropLast()

    let fiveMessage = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: fiveEvents)
    let sixMessage = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: sixWithOldest)

    #expect(fiveMessage.contains("kept-1"))
    #expect(fiveMessage.contains("kept-5"))
    #expect(!sixMessage.contains("dropped-0"))
    #expect(sixMessage.contains("kept-1"))
    #expect(sixMessage.contains("kept-5"))
  }

  @Test func preservesErrorLogEventOrderFromOldestRetainedToNewest() {
    let events = (1...6).map { index in
      VideoPlayerErrorLogEvent(
        errorDomain: "org.example.Order",
        errorStatusCode: index,
        errorComment: "order-\(index)",
        uri: nil)
    }

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: events)

    let firstRetained = message.range(of: "order-2")
    let lastRetained = message.range(of: "order-6")
    #expect(firstRetained != nil)
    #expect(lastRetained != nil)
    #expect(firstRetained!.lowerBound < lastRetained!.lowerBound)
    #expect(!message.contains("order-1"))
  }

  @Test func collapsesDuplicateErrorLogEventsAfterRedactingURIs() {
    let events = [
      VideoPlayerErrorLogEvent(
        errorDomain: "org.example.Dup",
        errorStatusCode: 403,
        errorComment: "forbidden",
        uri: "https://media.example.net/a.mp4?token=duplicate-secret"),
      VideoPlayerErrorLogEvent(
        errorDomain: "org.example.Dup",
        errorStatusCode: 403,
        errorComment: "forbidden",
        uri: "https://media.example.net/a.mp4?token=duplicate-secret"),
    ]

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: events)

    #expect(!message.contains("duplicate-secret"))
    #expect(
      message.components(separatedBy: "error log org.example.Dup (status 403)").count == 2)
  }

  @Test func formatsErrorLogEventsThatOnlyContainACredentialURI() {
    let events = [
      VideoPlayerErrorLogEvent(
        errorDomain: nil,
        errorStatusCode: Int.min,
        errorComment: "   ",
        uri: "https://media.example.net/only-uri.m3u8?X-Amz-Signature=uri-only-secret")
    ]

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: events)

    #expect(message.contains("error log status \(Int.min)"))
    #expect(message.contains("https://media.example.net/only-uri.m3u8"))
    #expect(!message.contains("uri-only-secret"))
  }

  @Test func redactsSecretsFromErrorLogCommentsAsWellAsURIs() {
    let commentSecret = "comment-refresh-secret"
    let uriSecret = "uri-signature-secret"
    let events = [
      VideoPlayerErrorLogEvent(
        errorDomain: "CoreMediaErrorDomain",
        errorStatusCode: -12660,
        errorComment:
          "HTTP 403 for https://media.example.net/secure.m3u8?Signature=\(uriSecret) refresh_token=\(commentSecret)",
        uri: "https://media.example.net/secure.m3u8?Signature=\(uriSecret)")
    ]

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: events)

    #expect(message.contains("https://media.example.net/secure.m3u8"))
    #expect(!message.contains(uriSecret))
    #expect(!message.contains(commentSecret))
  }

  @Test func redactsRefreshTokensClientSecretsAndPrefixedTokenAssignments() {
    let redacted = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in:
        "denied refresh_token=REFRESHSECRET id_token=IDSECRET client_secret=CLIENTSECRET session_token=SESSIONSECRET"
    )

    #expect(!redacted.contains("REFRESHSECRET"))
    #expect(!redacted.contains("IDSECRET"))
    #expect(!redacted.contains("CLIENTSECRET"))
    #expect(!redacted.contains("SESSIONSECRET"))
  }

  @Test func redactsBearerTokensAndCookieSessionValues() {
    let bearer = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.payload.sig"
    let cookie = "COOKIESECRETVALUE"
    let redacted = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in: "Authorization: Bearer \(bearer) Cookie: session=\(cookie); Path=/")

    #expect(!redacted.contains(bearer))
    #expect(!redacted.contains(cookie))
  }

  @Test func redactsColonSeparatedCredentialAssignments() {
    let redacted = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in: "login failed password: hunter2 api_key: abcd-efgh")

    #expect(!redacted.contains("hunter2"))
    #expect(!redacted.contains("abcd-efgh"))
  }

  @Test func redactsCloudFrontAndAWSCredentialAssignmentsOutsideURLs() {
    let redacted = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in:
        "denied X-Amz-Credential=AKIAEXAMPLEKEY X-Amz-Security-Token=SESSIONTOKEN AWSAccessKeyId=AKIAIOSFODNN7EXAMPLE Key-Pair-Id=APKAEXAMPLE"
    )

    #expect(!redacted.contains("AKIAEXAMPLEKEY"))
    #expect(!redacted.contains("SESSIONTOKEN"))
    #expect(!redacted.contains("AKIAIOSFODNN7EXAMPLE"))
    #expect(!redacted.contains("APKAEXAMPLE"))
  }

  @Test func redactsQueryParametersOnURLsWithPortsIPv6HostsAndUnicodePaths() {
    let portSecret = "port-secret"
    let ipv6Secret = "ipv6-secret"
    let unicodeSecret = "unicode-secret"
    let redacted = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in:
        "a https://media.example.net:8443/v.mp4?Policy=\(portSecret) b https://[2001:db8::1]/v.mp4?token=\(ipv6Secret) c https://exämple.com/vídeo.mp4?token=\(unicodeSecret)"
    )

    #expect(redacted.contains("https://media.example.net:8443/v.mp4"))
    #expect(redacted.contains("https://[2001:db8::1]/v.mp4"))
    #expect(!redacted.contains(portSecret))
    #expect(!redacted.contains(ipv6Secret))
    #expect(!redacted.contains(unicodeSecret))
  }

  @Test func redactsUserInfoWhenOnlyAUsernameOrPasswordIsPresent() {
    let usernameOnly = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in: "https://alice@cdn.example.net/v.mp4")
    let passwordOnly = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in: "https://:s3cret-password@cdn.example.net/v.mp4")

    #expect(usernameOnly == "https://cdn.example.net/v.mp4")
    #expect(!passwordOnly.contains("s3cret-password"))
    #expect(passwordOnly.contains("https://cdn.example.net/v.mp4"))
  }

  @Test func redactsEachURLIndependentlyWhenSeveralAppearInOneString() {
    let redacted = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in: "redirect https://a.example/x?sig=AAA111 to https://b.example/y?sig=BBB222.")

    #expect(redacted.contains("https://a.example/x"))
    #expect(redacted.contains("https://b.example/y"))
    #expect(!redacted.contains("AAA111"))
    #expect(!redacted.contains("BBB222"))
    #expect(redacted.hasSuffix("."))
  }

  @Test func redactsSchemeLessQueryTokensWithoutDroppingUnrelatedParameters() {
    let redacted = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in: "cdn.example.net/v.mp4?token=SCHEMLESSSECRET&expires=1")

    #expect(!redacted.contains("SCHEMLESSSECRET"))
    #expect(redacted.contains("expires=1"))
  }

  @Test func doesNotCopyFailingURLUserInfoKeysIntoTheLoadFailureMessage() {
    let secret = "failing-url-secret"
    let failingURL = URL(string: "https://media.example.net/v.mp4?token=\(secret)")!
    let error = NSError(
      domain: NSURLErrorDomain,
      code: -1100,
      userInfo: [
        NSLocalizedDescriptionKey: "not found",
        NSURLErrorFailingURLErrorKey: failingURL,
        NSURLErrorFailingURLStringErrorKey: failingURL.absoluteString,
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains("NSURLErrorDomain (-1100)"))
    #expect(!message.contains(secret))
  }

  @Test func combinesNSErrorDetailsWithErrorLogEventsWithoutLeakingQueryTokens() {
    let secret = "combined-query-secret"
    let error = NSError(
      domain: "org.example.Combined",
      code: -1,
      userInfo: [NSLocalizedDescriptionKey: "item failed"])
    let events = [
      VideoPlayerErrorLogEvent(
        errorDomain: "org.example.CombinedLog",
        errorStatusCode: 401,
        errorComment: "unauthorized",
        uri: "https://media.example.net/combined.mp4?access_token=\(secret)")
    ]

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: events)

    #expect(message.contains("org.example.Combined (-1)"))
    #expect(message.contains("item failed"))
    #expect(message.contains("error log org.example.CombinedLog (status 401)"))
    #expect(!message.contains(secret))
  }

  @Test func preservesNewlinesInsideLocalizedDescriptionsAfterRedactingTokens() {
    let error = NSError(
      domain: "org.example.Newline",
      code: 1,
      userInfo: [NSLocalizedDescriptionKey: "line1\nline2 token=NEWLINESECRET"])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains("line1\nline2"))
    #expect(!message.contains("NEWLINESECRET"))
  }

  @Test func doesNotTruncateVeryLongLocalizedDescriptions() {
    let longDescription = String(repeating: "あ", count: 5000)
    let error = NSError(
      domain: "org.example.Long",
      code: 1,
      userInfo: [NSLocalizedDescriptionKey: longDescription])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains(longDescription))
    #expect(message.count > 5000)
  }
}

/// An `NSError` that can point at a peer error, used to test mutual cycles.
private final class CyclicPeerNSError: NSError, @unchecked Sendable {
  var peer: NSError?

  override var userInfo: [String: Any] {
    var info: [String: Any] = [
      NSLocalizedDescriptionKey: "peer-\(code)"
    ]
    if let peer {
      info[NSUnderlyingErrorKey] = peer
    }
    return info
  }
}
