// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// The outcome of a parse that did not fail.
///
/// `.partial` means every byte seen so far is valid but the input ends
/// before the value is complete: read more bytes and parse again from the
/// start of the buffer.
public enum ParseStatus<Value: Sendable>: Sendable {
    /// The input contained a complete value.
    case complete(Value)
    /// The input is a valid prefix; more bytes are needed.
    case partial

    /// `true` for ``complete(_:)``.
    public var isComplete: Bool {
        if case .complete = self { return true }
        return false
    }

    /// `true` for ``partial``.
    public var isPartial: Bool { !isComplete }

    /// The completed value, or `nil` when partial.
    public var value: Value? {
        if case .complete(let v) = self { return v }
        return nil
    }
}

extension ParseStatus: Equatable where Value: Equatable {}
extension ParseStatus: Hashable where Value: Hashable {}

/// One header field.
///
/// The name is a validated RFC 9110 token, so it is stored as a `String`.
/// The value is opaque bytes (it may legally contain obs-text), stored as
/// a zero-copy slice of the buffer that was parsed.
public struct HTTPHeader: Sendable, Equatable, Hashable {
    /// The field name, exactly as received (case preserved).
    public var name: String
    /// The field value with leading and trailing whitespace removed.
    public var value: ArraySlice<UInt8>

    public init(name: String, value: ArraySlice<UInt8>) {
        self.name = name
        self.value = value
    }

    /// The value decoded as UTF-8, or `nil` if it is not valid UTF-8.
    public var valueString: String? { validUTF8String(value) }
}

/// A parsed request head: request line plus header fields.
public struct HTTPRequestHead: Sendable, Equatable, Hashable {
    /// The request method, such as `GET`.
    public var method: String
    /// The request target, such as `/index.html?q=1`.
    public var path: String
    /// The minor version: `0` for HTTP/1.0, `1` for HTTP/1.1.
    public var version: UInt8
    /// Header fields in the order received.
    public var headers: [HTTPHeader]
    /// Number of bytes the head occupies, i.e. the offset of the body
    /// relative to the start of the parsed buffer.
    public var headLength: Int

    public init(method: String, path: String, version: UInt8, headers: [HTTPHeader], headLength: Int) {
        self.method = method
        self.path = path
        self.version = version
        self.headers = headers
        self.headLength = headLength
    }
}

/// A parsed response head: status line plus header fields.
public struct HTTPResponseHead: Sendable, Equatable, Hashable {
    /// The minor version: `0` for HTTP/1.0, `1` for HTTP/1.1.
    public var version: UInt8
    /// The three-digit status code.
    public var code: UInt16
    /// The reason phrase. Empty when missing, and also empty when it
    /// contains obs-text bytes (matching httparse).
    public var reason: String
    /// Header fields in the order received.
    public var headers: [HTTPHeader]
    /// Number of bytes the head occupies (offset of the body).
    public var headLength: Int

    public init(version: UInt8, code: UInt16, reason: String, headers: [HTTPHeader], headLength: Int) {
        self.version = version
        self.code = code
        self.reason = reason
        self.headers = headers
        self.headLength = headLength
    }
}

/// A block of header fields parsed on its own (for example trailers).
public struct HTTPHeaderBlock: Sendable, Equatable, Hashable {
    /// Header fields in the order received.
    public var headers: [HTTPHeader]
    /// Number of bytes consumed, including the terminating empty line.
    public var length: Int

    public init(headers: [HTTPHeader], length: Int) {
        self.headers = headers
        self.length = length
    }
}

/// A parsed chunk-size line from a `Transfer-Encoding: chunked` body.
public struct HTTPChunkSize: Sendable, Equatable, Hashable {
    /// Number of bytes the size line occupies (including CRLF and any
    /// chunk extensions, which are skipped).
    public var length: Int
    /// The size of the chunk data that follows.
    public var size: UInt64

    public init(length: Int, size: UInt64) {
        self.length = length
        self.size = size
    }
}

/// Parser options. Every option defaults to the strict behavior of
/// httparse's `ParserConfig::default()`.
public struct HTTPParserConfig: Sendable, Equatable, Hashable {
    /// Maximum number of header fields accepted before throwing
    /// ``HTTPParseError/tooManyHeaders``.
    public var maxHeaders: Int
    /// Accept `Name : value` (whitespace before the colon) in responses.
    public var allowSpacesAfterHeaderNameInResponses: Bool
    /// Accept runs of spaces between request-line components.
    public var allowMultipleSpacesInRequestLineDelimiters: Bool
    /// Accept runs of spaces between status-line components.
    public var allowMultipleSpacesInResponseStatusDelimiters: Bool
    /// Accept obsolete line folding (RFC 9112 § 5.2) in response headers.
    public var allowObsoleteMultilineHeadersInResponses: Bool
    /// Accept whitespace before the first header name.
    public var allowSpaceBeforeFirstHeaderName: Bool
    /// Skip, rather than reject, malformed header lines in requests.
    public var ignoreInvalidHeadersInRequests: Bool
    /// Skip, rather than reject, malformed header lines in responses.
    public var ignoreInvalidHeadersInResponses: Bool

    public init(
        maxHeaders: Int = 100,
        allowSpacesAfterHeaderNameInResponses: Bool = false,
        allowMultipleSpacesInRequestLineDelimiters: Bool = false,
        allowMultipleSpacesInResponseStatusDelimiters: Bool = false,
        allowObsoleteMultilineHeadersInResponses: Bool = false,
        allowSpaceBeforeFirstHeaderName: Bool = false,
        ignoreInvalidHeadersInRequests: Bool = false,
        ignoreInvalidHeadersInResponses: Bool = false
    ) {
        self.maxHeaders = maxHeaders
        self.allowSpacesAfterHeaderNameInResponses = allowSpacesAfterHeaderNameInResponses
        self.allowMultipleSpacesInRequestLineDelimiters = allowMultipleSpacesInRequestLineDelimiters
        self.allowMultipleSpacesInResponseStatusDelimiters = allowMultipleSpacesInResponseStatusDelimiters
        self.allowObsoleteMultilineHeadersInResponses = allowObsoleteMultilineHeadersInResponses
        self.allowSpaceBeforeFirstHeaderName = allowSpaceBeforeFirstHeaderName
        self.ignoreInvalidHeadersInRequests = ignoreInvalidHeadersInRequests
        self.ignoreInvalidHeadersInResponses = ignoreInvalidHeadersInResponses
    }
}

/// Decodes `bytes` as UTF-8, returning `nil` if they are not valid UTF-8.
func validUTF8String(_ bytes: ArraySlice<UInt8>) -> String? {
    let s = String(decoding: bytes, as: UTF8.self)
    // Invalid sequences decode to U+FFFD, which changes the byte sequence.
    return s.utf8.elementsEqual(bytes) ? s : nil
}
