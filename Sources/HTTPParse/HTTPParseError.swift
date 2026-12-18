// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// The single error type thrown by every `HTTPParse` entry point.
///
/// Incomplete input is **not** an error: it is reported as
/// ``ParseStatus/partial``. An error means the bytes seen so far can never
/// become a valid HTTP/1.x message head.
public enum HTTPParseError: Error, Sendable, Equatable, Hashable, CustomStringConvertible {
    /// Invalid byte in a header name.
    case headerName
    /// Invalid byte in a header value.
    case headerValue
    /// Invalid byte in a line terminator.
    case newLine
    /// Invalid byte in the response status line (code or reason phrase).
    case status
    /// Invalid byte where a token (method) or request target was required.
    case token
    /// More headers than ``HTTPParserConfig/maxHeaders`` allows.
    case tooManyHeaders
    /// Invalid byte in the HTTP version.
    case version
    /// Invalid chunk-size line in a chunked body.
    case invalidChunkSize

    public var description: String {
        switch self {
        case .headerName: "invalid header name"
        case .headerValue: "invalid header value"
        case .newLine: "invalid new line"
        case .status: "invalid response status"
        case .token: "invalid token"
        case .tooManyHeaders: "too many headers"
        case .version: "invalid HTTP version"
        case .invalidChunkSize: "invalid chunk size"
        }
    }
}
