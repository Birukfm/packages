// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import Foundation

/// Diagnostic fields copied from an `AVPlayerItemErrorLogEvent`.
///
/// `AVPlayerItemErrorLogEvent` has no public initializer, so tests construct this
/// value type instead of a live AVFoundation event.
struct VideoPlayerErrorLogEvent: Equatable {
  /// The error domain reported by the player item, if any.
  let errorDomain: String?
  /// The error status code reported by the player item.
  let errorStatusCode: Int
  /// A human-readable comment from the error log, if any.
  let errorComment: String?
  /// The URI associated with the error log event, if any.
  let uri: String?
}

/// Builds load-failure messages for AVFoundation playback errors.
///
/// Messages include `NSError` domain and code, the underlying error chain, and
/// `AVPlayerItem` error-log events. URLs are rewritten so query parameters,
/// fragments, and user info are not included. Credential assignments, bearer
/// tokens, cookies, and cloud signing keys are also redacted.
enum VideoPlayerErrorFormatter {
  /// Prefix used for every video load failure message.
  static let failedToLoadVideoPrefix = "Failed to load video"

  /// Maximum number of nested underlying errors to include.
  static let maximumUnderlyingErrorDepth = 8

  /// Maximum number of error-log events to include, counting from the most recent.
  static let maximumErrorLogEvents = 5

  /// Returns a diagnostic message for a failed video load.
  ///
  /// - Parameters:
  ///   - error: The player item or asset error, if AVFoundation provided one.
  ///   - errorLogEvents: Events from `AVPlayerItem.errorLog()`, if any.
  static func failedToLoadVideoMessage(
    error: Error?,
    errorLogEvents: [VideoPlayerErrorLogEvent]
  ) -> String {
    var details = OrderedUniqueStrings()
    details.append(failedToLoadVideoPrefix)
    if let error {
      appendErrorChain(error as NSError, to: &details)
    }
    appendErrorLogEvents(errorLogEvents, to: &details)
    return details.joined(separator: ": ")
  }

  /// Removes URL secrets and credential material from `text`.
  static func redactSensitiveDetails(in text: String) -> String {
    var redacted = redactURLs(in: text)
    redacted = redactCredentialHeaders(in: redacted)
    redacted = redactBearerTokens(in: redacted)
    return redactTokenAssignments(in: redacted)
  }

  private static func appendErrorChain(_ error: NSError, to details: inout OrderedUniqueStrings) {
    var visitedErrors = Set<ObjectIdentifier>()
    appendErrorAndUnderlyingErrors(
      error, isUnderlying: false, depth: 0, visitedErrors: &visitedErrors, to: &details)
  }

  private static func appendErrorAndUnderlyingErrors(
    _ error: NSError,
    isUnderlying: Bool,
    depth: Int,
    visitedErrors: inout Set<ObjectIdentifier>,
    to details: inout OrderedUniqueStrings
  ) {
    if depth >= maximumUnderlyingErrorDepth { return }
    let identifier = ObjectIdentifier(error)
    if visitedErrors.contains(identifier) { return }
    visitedErrors.insert(identifier)
    appendNSError(error, isUnderlying: isUnderlying, to: &details)
    for underlyingError in underlyingErrors(from: error) {
      appendErrorAndUnderlyingErrors(
        underlyingError,
        isUnderlying: true,
        depth: depth + 1,
        visitedErrors: &visitedErrors,
        to: &details)
    }
  }

  private static func appendNSError(
    _ error: NSError,
    isUnderlying: Bool,
    to details: inout OrderedUniqueStrings
  ) {
    let domainAndCode = "\(error.domain) (\(error.code))"
    details.append(isUnderlying ? "underlying \(domainAndCode)" : domainAndCode)
    details.append(sanitized(error.localizedDescription))
    details.append(sanitized(error.localizedFailureReason))
  }

  private static func underlyingErrors(from error: NSError) -> [NSError] {
    var underlyingErrors: [NSError] = []
    if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
      underlyingErrors.append(underlying)
    } else if let underlying = error.userInfo[NSUnderlyingErrorKey] as? Error {
      underlyingErrors.append(underlying as NSError)
    }
    if let multipleUnderlying = error.userInfo[multipleUnderlyingErrorsUserInfoKey] as? [NSError] {
      underlyingErrors.append(contentsOf: multipleUnderlying)
    } else if let multipleUnderlying = error.userInfo[multipleUnderlyingErrorsUserInfoKey]
      as? [Error]
    {
      underlyingErrors.append(contentsOf: multipleUnderlying.map { $0 as NSError })
    }
    return underlyingErrors
  }

  private static func appendErrorLogEvents(
    _ events: [VideoPlayerErrorLogEvent],
    to details: inout OrderedUniqueStrings
  ) {
    let recentEvents = events.suffix(maximumErrorLogEvents)
    for event in recentEvents {
      details.append(formattedErrorLogEvent(event))
    }
  }

  private static func formattedErrorLogEvent(_ event: VideoPlayerErrorLogEvent) -> String? {
    var parts: [String] = ["error log"]
    if let domain = sanitized(event.errorDomain) {
      parts.append("\(domain) (status \(event.errorStatusCode))")
    } else {
      parts.append("status \(event.errorStatusCode)")
    }
    if let comment = sanitized(event.errorComment) {
      parts.append(comment)
    }
    if let uri = sanitized(event.uri) {
      parts.append(uri)
    }
    if parts.count == 1 {
      return nil
    }
    return parts.joined(separator: " ")
  }

  private static func sanitized(_ text: String?) -> String? {
    guard let text else { return nil }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return nil }
    return redactSensitiveDetails(in: trimmed)
  }

  private static func redactURLs(in text: String) -> String {
    guard let expression = urlExpression else { return text }
    let nsText = text as NSString
    let matches = expression.matches(
      in: text, options: [], range: NSRange(location: 0, length: nsText.length))
    if matches.isEmpty { return text }

    var result = text
    for match in matches.reversed() {
      guard let range = Range(match.range, in: result) else { continue }
      let rawURL = String(result[range])
      let (urlText, trailingPunctuation) = splitTrailingPunctuation(from: rawURL)
      let redactedURL = redactedURLString(urlText)
      result.replaceSubrange(range, with: redactedURL + trailingPunctuation)
    }
    return result
  }

  private static func redactedURLString(_ rawURL: String) -> String {
    guard var components = URLComponents(string: rawURL) else {
      return stripQueryAndFragment(from: rawURL)
    }
    let hadSecretURLParts =
      components.user != nil || components.password != nil || components.query != nil
      || components.fragment != nil || rawURL.contains("?") || rawURL.contains("#")
    components.user = nil
    components.password = nil
    components.query = nil
    components.fragment = nil
    if let rebuilt = components.string, !rebuilt.isEmpty {
      return rebuilt
    }
    return hadSecretURLParts ? stripQueryAndFragment(from: rawURL) : rawURL
  }

  private static func stripQueryAndFragment(from rawURL: String) -> String {
    var result = rawURL
    if let queryIndex = result.firstIndex(of: "?") {
      result = String(result[..<queryIndex])
    }
    if let fragmentIndex = result.firstIndex(of: "#") {
      result = String(result[..<fragmentIndex])
    }
    return result
  }

  private static func splitTrailingPunctuation(from rawURL: String) -> (String, String) {
    var urlText = rawURL
    var trailing = ""
    while let last = urlText.last, trailingPunctuation.contains(last) {
      trailing = String(last) + trailing
      urlText.removeLast()
    }
    return (urlText, trailing)
  }

  private static func redactCredentialHeaders(in text: String) -> String {
    return replaceMatches(
      in: text,
      expression: credentialHeaderExpression
    ) { result, match in
      guard match.numberOfRanges >= 2,
        let keyRange = Range(match.range(at: 1), in: result)
      else { return nil }
      let key = String(result[keyRange])
      return "\(key): <redacted>"
    }
  }

  private static func redactBearerTokens(in text: String) -> String {
    return replaceMatches(
      in: text,
      expression: bearerTokenExpression
    ) { _, _ in
      return "Bearer <redacted>"
    }
  }

  private static func redactTokenAssignments(in text: String) -> String {
    return replaceMatches(
      in: text,
      expression: tokenAssignmentExpression
    ) { result, match in
      guard match.numberOfRanges >= 3,
        let keyRange = Range(match.range(at: 1), in: result),
        let separatorRange = Range(match.range(at: 2), in: result)
      else { return nil }
      let key = String(result[keyRange])
      let separator = String(result[separatorRange])
      let spacer = separator == ":" ? " " : ""
      return "\(key)\(separator)\(spacer)<redacted>"
    }
  }

  private static func replaceMatches(
    in text: String,
    expression: NSRegularExpression?,
    replacement: (String, NSTextCheckingResult) -> String?
  ) -> String {
    guard let expression else { return text }
    let nsText = text as NSString
    let matches = expression.matches(
      in: text, options: [], range: NSRange(location: 0, length: nsText.length))
    if matches.isEmpty { return text }

    var result = text
    for match in matches.reversed() {
      guard let replacementText = replacement(result, match),
        let fullRange = Range(match.range, in: result)
      else { continue }
      result.replaceSubrange(fullRange, with: replacementText)
    }
    return result
  }

  private static let trailingPunctuation: Set<Character> = [".", ",", ";", ":", ")", "]", "}"]
  private static var multipleUnderlyingErrorsUserInfoKey: String {
    #if canImport(Darwin)
      return NSMultipleUnderlyingErrorsKey
    #else
      return "NSMultipleUnderlyingErrorsKey"
    #endif
  }

  private static let urlExpression: NSRegularExpression? = try? NSRegularExpression(
    pattern: #"(?i)\b[a-z][a-z0-9+.-]*://[^\s<>"'\\]+"#,
    options: [])

  private static let credentialHeaderExpression: NSRegularExpression? = try? NSRegularExpression(
    pattern: #"(?i)\b(authorization|cookie|set-cookie)\s*:\s*([^\r\n]+)"#,
    options: [])

  private static let bearerTokenExpression: NSRegularExpression? = try? NSRegularExpression(
    pattern: #"(?i)\bBearer\s+[A-Za-z0-9._\-+/=]+"#,
    options: [])

  // (?<![A-Za-z0-9]) lets underscore-prefixed keys such as refresh_token match,
  // unlike \b which treats '_' as a word character.
  private static let tokenAssignmentExpression: NSRegularExpression? = try? NSRegularExpression(
    pattern:
      #"(?i)(?<![A-Za-z0-9])(x-amz-security-token|x-amz-credential|x-amz-signature|awsaccesskeyid|key-pair-id|refresh[_-]?token|session[_-]?token|access[_-]?token|id[_-]?token|client[_-]?secret|api[_-]?key|authorization|password|passwd|secret|signature|session|token|auth|sig)\s*([=:])\s*([^\s&,;]+)"#,
    options: [])
}

/// Collects unique, non-empty strings while preserving insertion order.
private struct OrderedUniqueStrings {
  private var values: [String] = []
  private var seen: Set<String> = []

  mutating func append(_ value: String?) {
    guard let value else { return }
    if seen.contains(value) { return }
    seen.insert(value)
    values.append(value)
  }

  func joined(separator: String) -> String {
    return values.joined(separator: separator)
  }
}
