// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import AVFoundation
import Foundation
import Testing

@testable import video_player_avfoundation

@MainActor struct VideoPlayerErrorFormatterTests {

  @Test func nilErrorAndMissingLogsReturnsPrefixOnly() {
    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: [])
    #expect(message == "Failed to load video")
  }

  @Test func bridgedSwiftErrorIncludesDomainAndCode() {
    let error = NSError(
      domain: "AVFoundationErrorDomain",
      code: -11828,
      userInfo: [NSLocalizedDescriptionKey: "Cannot Open"])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error as Error, errorLogEvents: [])

    #expect(message.contains("AVFoundationErrorDomain (-11828)"))
    #expect(message.contains("Cannot Open"))
  }

  @Test func includesDomainCodeAndLocalizedDescription() {
    let error = NSError(
      domain: "AVFoundationErrorDomain",
      code: -11800,
      userInfo: [NSLocalizedDescriptionKey: "Operation Stopped"])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains("Failed to load video"))
    #expect(message.contains("AVFoundationErrorDomain (-11800)"))
    #expect(message.contains("Operation Stopped"))
  }

  @Test func includesLocalizedFailureReason() {
    let error = NSError(
      domain: "AVFoundationErrorDomain",
      code: -11800,
      userInfo: [
        NSLocalizedDescriptionKey: "Operation Stopped",
        NSLocalizedFailureReasonErrorKey: "The server is not correctly configured.",
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains("The server is not correctly configured."))
  }

  @Test func walksUnderlyingErrorChain() {
    let rootCause = NSError(
      domain: "CoreMediaErrorDomain",
      code: -12939,
      userInfo: [
        NSLocalizedDescriptionKey:
          "byte range and no content length - error code is 200"
      ])
    let middleError = NSError(
      domain: NSOSStatusErrorDomain,
      code: -12939,
      userInfo: [
        NSLocalizedDescriptionKey: "The operation could not be completed",
        NSUnderlyingErrorKey: rootCause,
      ])
    let error = NSError(
      domain: "AVFoundationErrorDomain",
      code: -11800,
      userInfo: [
        NSLocalizedDescriptionKey: "Operation Stopped",
        NSUnderlyingErrorKey: middleError,
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains("AVFoundationErrorDomain (-11800)"))
    #expect(message.contains("underlying NSOSStatusErrorDomain (-12939)"))
    #expect(message.contains("underlying CoreMediaErrorDomain (-12939)"))
    #expect(message.contains("byte range and no content length - error code is 200"))
  }

  @Test func includesMultipleUnderlyingErrors() {
    let firstUnderlying = NSError(
      domain: "NSURLErrorDomain",
      code: -1009,
      userInfo: [NSLocalizedDescriptionKey: "The Internet connection appears to be offline."])
    let secondUnderlying = NSError(
      domain: "NSCocoaErrorDomain",
      code: 256,
      userInfo: [NSLocalizedDescriptionKey: "The file could not be opened."])
    let error = NSError(
      domain: "AVFoundationErrorDomain",
      code: -11800,
      userInfo: [
        NSLocalizedDescriptionKey: "Operation Stopped",
        NSMultipleUnderlyingErrorsKey: [firstUnderlying, secondUnderlying],
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains("underlying NSURLErrorDomain (-1009)"))
    #expect(message.contains("The Internet connection appears to be offline."))
    #expect(message.contains("underlying NSCocoaErrorDomain (256)"))
    #expect(message.contains("The file could not be opened."))
  }

  @Test func stopsWalkingUnderlyingErrorsAtCycles() {
    let cyclicError = CyclicNSError(
      domain: "CycleDomain",
      code: 3,
      userInfo: [NSLocalizedDescriptionKey: "cycle"])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: cyclicError, errorLogEvents: [])

    #expect(message.contains("CycleDomain (3)"))
    #expect(message.contains("cycle"))
  }

  @Test func stopsWalkingUnderlyingErrorsAtMaximumDepth() {
    var current = NSError(
      domain: "DepthDomain",
      code: 0,
      userInfo: [NSLocalizedDescriptionKey: "depth-0"])
    for depth in 1...12 {
      current = NSError(
        domain: "DepthDomain",
        code: depth,
        userInfo: [
          NSLocalizedDescriptionKey: "depth-\(depth)",
          NSUnderlyingErrorKey: current,
        ])
    }

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: current, errorLogEvents: [])

    #expect(message.contains("DepthDomain (12)"))
    #expect(message.contains("underlying DepthDomain (5)"))
    #expect(!message.contains("DepthDomain (4)"))
    #expect(!message.contains("depth-0"))
  }

  @Test func omitsBlankDescriptionsAndDuplicateDetails() {
    let underlying = NSError(
      domain: "AVFoundationErrorDomain",
      code: -11800,
      userInfo: [NSLocalizedDescriptionKey: "Operation Stopped"])
    let error = NSError(
      domain: "AVFoundationErrorDomain",
      code: -11800,
      userInfo: [
        NSLocalizedDescriptionKey: "Operation Stopped",
        NSLocalizedFailureReasonErrorKey: "   ",
        NSUnderlyingErrorKey: underlying,
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(
      message
        == "Failed to load video: AVFoundationErrorDomain (-11800): Operation Stopped: underlying AVFoundationErrorDomain (-11800)"
    )
  }

  @Test func includesErrorLogEvents() {
    let events = [
      VideoPlayerErrorLogEvent(
        errorDomain: "CoreMediaErrorDomain",
        errorStatusCode: -12939,
        errorComment: "byte range and no content length",
        uri: "https://cdn.example.com/video.mp4")
    ]

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: events)

    #expect(
      message.contains(
        "error log CoreMediaErrorDomain (status -12939) byte range and no content length https://cdn.example.com/video.mp4"
      ))
  }

  @Test func missingErrorLogProducesNoEvents() {
    #expect(videoPlayerErrorLogEvents(from: nil).isEmpty)
  }

  @Test func errorLogEventsWithMissingOptionalFieldsStillFormatStatus() {
    let events = [
      VideoPlayerErrorLogEvent(
        errorDomain: nil,
        errorStatusCode: 404,
        errorComment: nil,
        uri: nil)
    ]

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: events)

    #expect(message == "Failed to load video: error log status 404")
  }

  @Test func keepsOnlyTheMostRecentErrorLogEvents() {
    let events = (1...7).map { index in
      VideoPlayerErrorLogEvent(
        errorDomain: "TestDomain",
        errorStatusCode: index,
        errorComment: "event-\(index)",
        uri: nil)
    }

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: events)

    #expect(!message.contains("event-1"))
    #expect(!message.contains("event-2"))
    #expect(message.contains("event-3"))
    #expect(message.contains("event-7"))
  }

  @Test func redactsQueryParametersAndTokensFromDescriptions() {
    let error = NSError(
      domain: "NSURLErrorDomain",
      code: -1100,
      userInfo: [
        NSLocalizedDescriptionKey:
          "Failed to load https://cdn.example.com/video.mp4?token=super-secret&expires=99"
      ])

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: error, errorLogEvents: [])

    #expect(message.contains("https://cdn.example.com/video.mp4"))
    #expect(!message.contains("super-secret"))
    #expect(!message.contains("token="))
    #expect(!message.contains("expires=99"))
  }

  @Test func redactsQueryParametersFromErrorLogURIs() {
    let events = [
      VideoPlayerErrorLogEvent(
        errorDomain: "CoreMediaErrorDomain",
        errorStatusCode: -12660,
        errorComment: "HTTP 403",
        uri: "https://cdn.example.com/secure/video.m3u8?Signature=abc123&Key-Pair-Id=xyz")
    ]

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: events)

    #expect(message.contains("https://cdn.example.com/secure/video.m3u8"))
    #expect(!message.contains("abc123"))
    #expect(!message.contains("Signature="))
    #expect(!message.contains("Key-Pair-Id"))
  }

  @Test func redactsURLUserInfoAndFragments() {
    let redacted = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in: "See https://user:password@cdn.example.com/video.mp4#secret-fragment for details.")

    #expect(redacted.contains("https://cdn.example.com/video.mp4"))
    #expect(!redacted.contains("user:password"))
    #expect(!redacted.contains("secret-fragment"))
  }

  @Test func redactsStandaloneTokenAssignments() {
    let redacted = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in: "authorization failed token=abcd1234 signature=zzzz")

    #expect(redacted.contains("token=<redacted>"))
    #expect(redacted.contains("signature=<redacted>"))
    #expect(!redacted.contains("abcd1234"))
    #expect(!redacted.contains("zzzz"))
  }

  @Test func preservesTrailingPunctuationAfterRedactedURL() {
    let redacted = VideoPlayerErrorFormatter.redactSensitiveDetails(
      in: "Cannot open https://cdn.example.com/video.mp4?token=secret.")

    #expect(redacted == "Cannot open https://cdn.example.com/video.mp4.")
  }

  @Test func blankErrorLogFieldsStillIncludeStatusCode() {
    let events = [
      VideoPlayerErrorLogEvent(
        errorDomain: "   ",
        errorStatusCode: 0,
        errorComment: "",
        uri: nil)
    ]

    let message = VideoPlayerErrorFormatter.failedToLoadVideoMessage(
      error: nil, errorLogEvents: events)

    #expect(message == "Failed to load video: error log status 0")
  }
}

/// An `NSError` whose underlying error is itself, used to test cycle protection.
private final class CyclicNSError: NSError, @unchecked Sendable {
  override var userInfo: [String: Any] {
    return [
      NSLocalizedDescriptionKey: "cycle",
      NSUnderlyingErrorKey: self,
    ]
  }
}
