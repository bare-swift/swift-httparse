// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// A push-style HTTP/1.x message-head parser, translated from the Rust
/// `httparse` crate.
///
/// The parser never allocates for header values: each ``HTTPHeader/value``
/// is a slice of the buffer you pass in. It never reads past the end of the
/// buffer; when the head is not complete yet it returns
/// ``ParseStatus/partial`` and you call it again with more bytes.
///
/// ```swift
/// let parser = HTTPParser()
/// switch try parser.parseRequest(buffer) {
/// case .complete(let head):
///     let body = buffer[head.headLength...]
/// case .partial:
///     // read more bytes, then parse again
/// }
/// ```
public struct HTTPParser: Sendable, Equatable, Hashable {
    /// The options this parser applies.
    public var config: HTTPParserConfig

    /// Creates a parser. The default configuration is strict.
    public init(config: HTTPParserConfig = HTTPParserConfig()) {
        self.config = config
    }

    // MARK: - Requests

    /// Parses a request head (request line and header fields).
    public func parseRequest(_ bytes: [UInt8]) throws(HTTPParseError) -> ParseStatus<HTTPRequestHead> {
        try parseRequest(bytes[...])
    }

    /// Parses a request head (request line and header fields).
    ///
    /// ``HTTPRequestHead/headLength`` is relative to `bytes.startIndex`.
    public func parseRequest(_ bytes: ArraySlice<UInt8>) throws(HTTPParseError) -> ParseStatus<HTTPRequestHead> {
        var c = Cursor(bytes)
        guard try skipEmptyLines(&c) else { return .partial }
        guard let method = try parseToken(&c) else { return .partial }
        if config.allowMultipleSpacesInRequestLineDelimiters {
            guard skipSpaces(&c) else { return .partial }
        }
        guard let path = try parseURI(&c) else { return .partial }
        if config.allowMultipleSpacesInRequestLineDelimiters {
            guard skipSpaces(&c) else { return .partial }
        }
        guard let version = try parseVersion(&c) else { return .partial }
        guard try newline(&c) else { return .partial }

        let headerConfig = HeaderConfig(
            allowSpacesAfterHeaderName: false,
            allowObsoleteMultilineHeaders: false,
            allowSpaceBeforeFirstHeaderName: config.allowSpaceBeforeFirstHeaderName,
            ignoreInvalidHeaders: config.ignoreInvalidHeadersInRequests
        )
        guard let headers = try parseHeaderFields(&c, headerConfig, maxHeaders: config.maxHeaders) else {
            return .partial
        }
        return .complete(HTTPRequestHead(
            method: method, path: path, version: version,
            headers: headers, headLength: c.consumed
        ))
    }

    // MARK: - Responses

    /// Parses a response head (status line and header fields).
    public func parseResponse(_ bytes: [UInt8]) throws(HTTPParseError) -> ParseStatus<HTTPResponseHead> {
        try parseResponse(bytes[...])
    }

    /// Parses a response head (status line and header fields).
    ///
    /// ``HTTPResponseHead/headLength`` is relative to `bytes.startIndex`.
    public func parseResponse(_ bytes: ArraySlice<UInt8>) throws(HTTPParseError) -> ParseStatus<HTTPResponseHead> {
        var c = Cursor(bytes)
        guard try skipEmptyLines(&c) else { return .partial }
        guard let version = try parseVersion(&c) else { return .partial }
        guard let sp = c.next() else { return .partial }
        guard sp == .space else { throw .version }
        if config.allowMultipleSpacesInResponseStatusDelimiters {
            guard skipSpaces(&c) else { return .partial }
        }
        guard let code = try parseCode(&c) else { return .partial }

        // A SP introduces a reason phrase; a newline means no reason phrase;
        // anything else is a malformed status line.
        let reason: String
        guard let b = c.next() else { return .partial }
        switch b {
        case .space:
            if config.allowMultipleSpacesInResponseStatusDelimiters {
                guard skipSpaces(&c) else { return .partial }
            }
            guard let r = try parseReason(&c) else { return .partial }
            reason = r
        case .cr:
            guard let n = c.next() else { return .partial }
            guard n == .lf else { throw .status }
            reason = ""
        case .lf:
            reason = ""
        default:
            throw .status
        }

        let headerConfig = HeaderConfig(
            allowSpacesAfterHeaderName: config.allowSpacesAfterHeaderNameInResponses,
            allowObsoleteMultilineHeaders: config.allowObsoleteMultilineHeadersInResponses,
            allowSpaceBeforeFirstHeaderName: config.allowSpaceBeforeFirstHeaderName,
            ignoreInvalidHeaders: config.ignoreInvalidHeadersInResponses
        )
        guard let headers = try parseHeaderFields(&c, headerConfig, maxHeaders: config.maxHeaders) else {
            return .partial
        }
        return .complete(HTTPResponseHead(
            version: version, code: code, reason: reason,
            headers: headers, headLength: c.consumed
        ))
    }

    // MARK: - Standalone helpers

    /// Parses a block of header fields terminated by an empty line, with the
    /// strict default rules (for example chunked-body trailers).
    public static func parseHeaders(
        _ bytes: ArraySlice<UInt8>,
        maxHeaders: Int = 100
    ) throws(HTTPParseError) -> ParseStatus<HTTPHeaderBlock> {
        var c = Cursor(bytes)
        let cfg = HeaderConfig(
            allowSpacesAfterHeaderName: false,
            allowObsoleteMultilineHeaders: false,
            allowSpaceBeforeFirstHeaderName: false,
            ignoreInvalidHeaders: false
        )
        guard let headers = try parseHeaderFields(&c, cfg, maxHeaders: maxHeaders) else { return .partial }
        return .complete(HTTPHeaderBlock(headers: headers, length: c.consumed))
    }

    /// Parses a block of header fields terminated by an empty line.
    public static func parseHeaders(
        _ bytes: [UInt8],
        maxHeaders: Int = 100
    ) throws(HTTPParseError) -> ParseStatus<HTTPHeaderBlock> {
        try parseHeaders(bytes[...], maxHeaders: maxHeaders)
    }

    /// Parses a chunk-size line (`1a;ext=v\r\n`) of a chunked body.
    ///
    /// At least one hex digit is required, at most 16 are accepted, chunk
    /// extensions are skipped, and a bare LF inside an extension is
    /// rejected to avoid request smuggling.
    public static func parseChunkSize(_ bytes: ArraySlice<UInt8>) throws(HTTPParseError) -> ParseStatus<HTTPChunkSize> {
        var c = Cursor(bytes)
        var size: UInt64 = 0
        var inChunkSize = true
        var inExtension = false
        var count = 0
        while true {
            guard let b = c.next() else { return .partial }
            if inChunkSize, let digit = hexValue(b) {
                if count > 15 { throw .invalidChunkSize }
                count += 1
                size = size &* 16 &+ UInt64(digit)
                continue
            }
            // RFC 9112 § 7.1 requires at least one hex digit before any delimiter.
            if count == 0 { throw .invalidChunkSize }
            switch b {
            case .cr:
                guard let n = c.next() else { return .partial }
                guard n == .lf else { throw .invalidChunkSize }
                return .complete(HTTPChunkSize(length: c.consumed, size: size))
            case .semicolon where !inExtension:
                inExtension = true
                inChunkSize = false
            case .tab where !inExtension && !inChunkSize, .space where !inExtension && !inChunkSize:
                // Linear whitespace between the size and the ";" is ignored.
                break
            case .tab where inChunkSize, .space where inChunkSize:
                // Whitespace may follow the size, but no more digits can come.
                inChunkSize = false
            case .lf where inExtension:
                throw .invalidChunkSize
            default:
                if inExtension { break }
                throw .invalidChunkSize
            }
        }
    }

    /// Parses a chunk-size line of a chunked body.
    public static func parseChunkSize(_ bytes: [UInt8]) throws(HTTPParseError) -> ParseStatus<HTTPChunkSize> {
        try parseChunkSize(bytes[...])
    }
}

// MARK: - Internals

extension UInt8 {
    static let tab: UInt8 = 0x09
    static let lf: UInt8 = 0x0A
    static let cr: UInt8 = 0x0D
    static let space: UInt8 = 0x20
    static let colon: UInt8 = 0x3A
    static let semicolon: UInt8 = 0x3B
}

/// A forward-only read position in an `ArraySlice<UInt8>`.
struct Cursor {
    let buffer: ArraySlice<UInt8>
    var position: Int

    init(_ buffer: ArraySlice<UInt8>) {
        self.buffer = buffer
        self.position = buffer.startIndex
    }

    /// Bytes consumed since the start of the buffer.
    var consumed: Int { position - buffer.startIndex }

    @inline(__always)
    func peek() -> UInt8? {
        position < buffer.endIndex ? buffer[position] : nil
    }

    @inline(__always)
    mutating func next() -> UInt8? {
        guard position < buffer.endIndex else { return nil }
        defer { position += 1 }
        return buffer[position]
    }

    /// Advances past every byte for which `predicate` holds.
    @inline(__always)
    mutating func skip(while predicate: (UInt8) -> Bool) {
        while position < buffer.endIndex, predicate(buffer[position]) {
            position += 1
        }
    }

    func ascii(_ range: Range<Int>) -> String {
        String(decoding: buffer[range], as: UTF8.self)
    }
}

/// `tchar` from RFC 9110 § 5.6.2: used for methods and header names.
private let tokenTable: [Bool] = (0..<256).map { i in
    switch UInt8(i) {
    case UInt8(ascii: "A")...UInt8(ascii: "Z"),
         UInt8(ascii: "a")...UInt8(ascii: "z"),
         UInt8(ascii: "0")...UInt8(ascii: "9"):
        return true
    case UInt8(ascii: "!"), UInt8(ascii: "#"), UInt8(ascii: "$"), UInt8(ascii: "%"),
         UInt8(ascii: "&"), UInt8(ascii: "'"), UInt8(ascii: "*"), UInt8(ascii: "+"),
         UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "^"), UInt8(ascii: "_"),
         UInt8(ascii: "`"), UInt8(ascii: "|"), UInt8(ascii: "~"):
        return true
    default:
        return false
    }
}

/// Request-target bytes: `!`...`~` and obs-text (DEL and controls excluded).
private let uriTable: [Bool] = (0..<256).map { i in
    (0x21...0x7E).contains(i) || i >= 0x80
}

/// Header value bytes: HTAB, SP...`~`, and obs-text.
private let headerValueTable: [Bool] = (0..<256).map { i in
    i == 0x09 || (0x20...0x7E).contains(i) || i >= 0x80
}

@inline(__always) private func isToken(_ b: UInt8) -> Bool { tokenTable[Int(b)] }
@inline(__always) private func isURIByte(_ b: UInt8) -> Bool { uriTable[Int(b)] }
@inline(__always) private func isHeaderValueByte(_ b: UInt8) -> Bool { headerValueTable[Int(b)] }

private func hexValue(_ b: UInt8) -> UInt8? {
    switch b {
    case UInt8(ascii: "0")...UInt8(ascii: "9"): b - UInt8(ascii: "0")
    case UInt8(ascii: "a")...UInt8(ascii: "f"): b - UInt8(ascii: "a") + 10
    case UInt8(ascii: "A")...UInt8(ascii: "F"): b - UInt8(ascii: "A") + 10
    default: nil
    }
}

// Each helper returns `nil` (or `false`) when the input ran out, meaning
// "partial", and throws when it saw an invalid byte.

/// Skips leading empty lines (RFC 9112 § 2.2 robustness).
private func skipEmptyLines(_ c: inout Cursor) throws(HTTPParseError) -> Bool {
    while true {
        guard let b = c.peek() else { return false }
        if b == .cr {
            c.position += 1
            guard let n = c.next() else { return false }
            guard n == .lf else { throw .newLine }
        } else if b == .lf {
            c.position += 1
        } else {
            return true
        }
    }
}

private func skipSpaces(_ c: inout Cursor) -> Bool {
    c.skip(while: { $0 == .space })
    return c.peek() != nil
}

private func newline(_ c: inout Cursor) throws(HTTPParseError) -> Bool {
    guard let b = c.next() else { return false }
    switch b {
    case .cr:
        guard let n = c.next() else { return false }
        guard n == .lf else { throw .newLine }
        return true
    case .lf:
        return true
    default:
        throw .newLine
    }
}

private let http10: [UInt8] = Array("HTTP/1.0".utf8)
private let http11: [UInt8] = Array("HTTP/1.1".utf8)

private func parseVersion(_ c: inout Cursor) throws(HTTPParseError) -> UInt8? {
    if c.buffer.endIndex - c.position >= 8 {
        let eight = c.buffer[c.position..<(c.position + 8)]
        c.position += 8
        if eight.elementsEqual(http11) { return 1 }
        if eight.elementsEqual(http10) { return 0 }
        throw .version
    }
    // Fewer than 8 bytes: reject early if the prefix is already wrong.
    for expected in http11.prefix(7) {
        guard let b = c.next() else { return nil }
        guard b == expected else { throw .version }
    }
    return nil
}

/// Parses a method token followed by a single SP.
private func parseToken(_ c: inout Cursor) throws(HTTPParseError) -> String? {
    let start = c.position
    guard let first = c.next() else { return nil }
    // The first byte must be a token byte; a SP here would be an empty token.
    guard isToken(first) else { throw .token }
    while true {
        guard let b = c.next() else { return nil }
        if b == .space { return c.ascii(start..<(c.position - 1)) }
        guard isToken(b) else { throw .token }
    }
}

/// Parses a request target followed by a single SP. Must be valid UTF-8.
private func parseURI(_ c: inout Cursor) throws(HTTPParseError) -> String? {
    let start = c.position
    c.skip(while: isURIByte)
    let end = c.position
    guard let b = c.next() else { return nil }
    guard b == .space, end > start else { throw .token }
    guard let s = validUTF8String(c.buffer[start..<end]) else { throw .token }
    return s
}

private func parseCode(_ c: inout Cursor) throws(HTTPParseError) -> UInt16? {
    var code: UInt16 = 0
    for _ in 0..<3 {
        guard let b = c.next() else { return nil }
        guard b >= UInt8(ascii: "0"), b <= UInt8(ascii: "9") else { throw .status }
        code = code * 10 + UInt16(b - UInt8(ascii: "0"))
    }
    return code
}

/// `reason-phrase = *( HTAB / SP / VCHAR / obs-text )`, then a newline.
/// Returns "" if obs-text was present, as httparse does.
private func parseReason(_ c: inout Cursor) throws(HTTPParseError) -> String? {
    let start = c.position
    var seenObsText = false
    while true {
        guard let b = c.next() else { return nil }
        if b == .cr {
            guard let n = c.next() else { return nil }
            guard n == .lf else { throw .status }
            return seenObsText ? "" : c.ascii(start..<(c.position - 2))
        } else if b == .lf {
            return seenObsText ? "" : c.ascii(start..<(c.position - 1))
        } else if b >= 0x80 {
            seenObsText = true
        } else if !(b == .tab || b == .space || (0x21...0x7E).contains(b)) {
            throw .status
        }
    }
}

struct HeaderConfig {
    var allowSpacesAfterHeaderName: Bool
    var allowObsoleteMultilineHeaders: Bool
    var allowSpaceBeforeFirstHeaderName: Bool
    var ignoreInvalidHeaders: Bool
}

/// Parses header lines up to and including the terminating empty line.
private func parseHeaderFields(
    _ c: inout Cursor,
    _ config: HeaderConfig,
    maxHeaders: Int
) throws(HTTPParseError) -> [HTTPHeader]? {
    var headers: [HTTPHeader] = []

    headerLoop: while true {
        var b: UInt8 = 0
        var invalid = HTTPParseError.headerName

        header: do {
            guard let first = c.next() else { return nil }
            b = first
            // An empty line ends the head.
            if b == .cr {
                guard let n = c.next() else { return nil }
                guard n == .lf else { throw .newLine }
                return headers
            }
            if b == .lf { return headers }

            if !isToken(b) {
                if config.allowSpaceBeforeFirstHeaderName && headers.isEmpty && (b == .space || b == .tab) {
                    c.skip(while: { $0 == .space || $0 == .tab })
                    continue headerLoop
                }
                invalid = .headerName
                break header
            }

            // Name: token bytes up to the colon.
            let nameStart = c.position - 1
            c.skip(while: isToken)
            let nameEnd = c.position
            guard let afterName = c.next() else { return nil }
            b = afterName
            if b != .colon {
                var foundColon = false
                if config.allowSpacesAfterHeaderName {
                    while b == .space || b == .tab {
                        guard let n = c.next() else { return nil }
                        b = n
                        if b == .colon {
                            foundColon = true
                            break
                        }
                    }
                }
                if !foundColon {
                    invalid = .headerName
                    break header
                }
            }
            let name = c.ascii(nameStart..<nameEnd)

            // Value: skip leading whitespace, then read to end of line.
            var valueStart = c.position
            var valueEnd = c.position

            value: do {
                whitespace: while true {
                    guard let n = c.next() else { return nil }
                    b = n
                    if b == .space || b == .tab {
                        valueStart = c.position
                        continue whitespace
                    }
                    if isHeaderValueByte(b) { break whitespace }

                    if b == .cr {
                        guard let lf = c.next() else { return nil }
                        guard lf == .lf else { throw .headerValue }
                    } else if b != .lf {
                        invalid = .headerValue
                        break header
                    }
                    if config.allowObsoleteMultilineHeaders {
                        guard let p = c.peek() else { return nil }
                        if p == .space || p == .tab { continue whitespace }
                    }
                    // Empty value.
                    valueStart = c.position
                    valueEnd = c.position
                    break value
                }

                lines: while true {
                    c.skip(while: isHeaderValueByte)
                    guard let n = c.next() else { return nil }
                    b = n
                    let terminator: Int
                    if b == .cr {
                        guard let lf = c.next() else { return nil }
                        guard lf == .lf else { throw .headerValue }
                        terminator = 2
                    } else if b == .lf {
                        terminator = 1
                    } else {
                        invalid = .headerValue
                        break header
                    }
                    if config.allowObsoleteMultilineHeaders {
                        guard let p = c.peek() else { return nil }
                        if p == .space || p == .tab { continue lines }
                    }
                    valueEnd = c.position - terminator
                    break value
                }
            }

            guard headers.count < maxHeaders else { throw .tooManyHeaders }

            // Trim trailing whitespace (and folded line breaks).
            while valueEnd > valueStart {
                let last = c.buffer[valueEnd - 1]
                guard last == .space || last == .tab || last == .cr || last == .lf else { break }
                valueEnd -= 1
            }
            headers.append(HTTPHeader(name: name, value: c.buffer[valueStart..<valueEnd]))
            continue headerLoop
        }

        // The line is malformed. Either reject it, or skip to the next line.
        if !config.ignoreInvalidHeaders { throw invalid }
        while true {
            if b == .cr {
                guard let n = c.next() else { return nil }
                guard n == .lf else { throw invalid }
                break
            }
            if b == .lf { break }
            if b == 0 { throw invalid }
            guard let n = c.next() else { return nil }
            b = n
        }
    }
}
