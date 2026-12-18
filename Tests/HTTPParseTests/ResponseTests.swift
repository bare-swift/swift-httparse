// SPDX-License-Identifier: Apache-2.0
// Ported from httparse src/lib.rs `mod tests` (res! cases and response fns).

import Testing
@testable import HTTPParse

@Suite("Responses (httparse res! vectors)")
struct ResponseTests {
    func complete(_ input: [UInt8], _ config: HTTPParserConfig = HTTPParserConfig(maxHeaders: upstreamHeaderCount)) throws -> HTTPResponseHead {
        let head = try #require(try response(input, config).value)
        #expect(head.headLength == input.count)
        return head
    }

    @Test func responseSimple() throws {
        let r = try complete(bytes("HTTP/1.1 200 OK\r\n\r\n"))
        #expect(r.version == 1)
        #expect(r.code == 200)
        #expect(r.reason == "OK")
    }

    @Test func responseNewlines() throws {
        _ = try complete(bytes("HTTP/1.0 403 Forbidden\nServer: foo.bar\n\n"))
    }

    @Test func responseReasonMissing() throws {
        let r = try complete(bytes("HTTP/1.1 200 \r\n\r\n"))
        #expect(r.code == 200)
        #expect(r.reason == "")
    }

    @Test func responseReasonMissingNoSpace() throws {
        let r = try complete(bytes("HTTP/1.1 200\r\n\r\n"))
        #expect(r.code == 200)
        #expect(r.reason == "")
    }

    @Test func responseReasonMissingNoSpaceWithHeaders() throws {
        let r = try complete(bytes("HTTP/1.1 200\r\nFoo: bar\r\n\r\n"))
        #expect(r.reason == "")
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "Foo")
        #expect(r.headers[0].value == slice("bar"))
    }

    @Test func responseReasonWithSpaceAndTab() throws {
        let r = try complete(bytes("HTTP/1.1 101 Switching Protocols\t\r\n\r\n"))
        #expect(r.code == 101)
        #expect(r.reason == "Switching Protocols\t")
    }

    @Test func responseReasonWithObsoleteTextByte() throws {
        let r = try complete(bytes("HTTP/1.1 200 X") + [0xFF] + bytes("Z\r\n\r\n"))
        #expect(r.code == 200)
        #expect(r.reason == "") // empty-string fallback for obs-text
    }

    @Test func responseReasonWithNulByte() {
        #expect(responseError(bytes("HTTP/1.1 200 \0\r\n\r\n")) == .status)
    }

    @Test(arguments: ["HTTP/1.1", "HTTP/1.1 200"])
    func responsePartial(_ input: String) throws {
        #expect(try response(bytes(input)) == .partial)
    }

    @Test func responsePartialParsesHeadersAsMuchAsItCan() throws {
        #expect(try response(bytes("HTTP/1.1 200 OK\r\nServer: yolo\r\n")) == .partial)
    }

    @Test func responseEmptyLinesPrefixLfOnly() throws {
        _ = try complete(bytes("\n\nHTTP/1.1 200 OK\n\n"))
    }

    @Test func responseNoCr() throws {
        let r = try complete(bytes("HTTP/1.0 200\nContent-type: text/html\n\n"))
        #expect(r.version == 0)
        #expect(r.code == 200)
        #expect(r.reason == "")
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "Content-type")
        #expect(r.headers[0].value == slice("text/html"))
    }

    static let whitespaceBeforeColon = bytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Credentials : true\r\nBread: baguette\r\n\r\n")

    @Test func forbidResponseWithWhitespaceBetweenHeaderNameAndColon() {
        #expect(responseError(Self.whitespaceBeforeColon, HTTPParserConfig(maxHeaders: 2)) == .headerName)
    }

    @Test func allowResponseWithWhitespaceBetweenHeaderNameAndColon() throws {
        let r = try #require(try response(Self.whitespaceBeforeColon, HTTPParserConfig(maxHeaders: 2, allowSpacesAfterHeaderNameInResponses: true)).value)
        #expect(r.headLength == 77)
        #expect(r.reason == "OK")
        #expect(r.headers.count == 2)
        #expect(r.headers[0].name == "Access-Control-Allow-Credentials")
        #expect(r.headers[0].value == slice("true"))
        #expect(r.headers[1].name == "Bread")
        #expect(r.headers[1].value == slice("baguette"))
    }

    @Test func ignoreHeaderLineWithWhitespacesAfterHeaderNameInResponse() throws {
        let r = try #require(try response(Self.whitespaceBeforeColon, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInResponses: true)).value)
        #expect(r.headLength == 77)
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "Bread")
        #expect(r.headers[0].value == slice("baguette"))
    }

    static let folding = HTTPParserConfig(maxHeaders: 1, allowObsoleteMultilineHeadersInResponses: true)

    @Test(arguments: [
        ("HTTP/1.1 200 OK\r\nLine-Folded-Header: \r\n   \r\n hello there\r\n\r\n", "hello there"),
        ("HTTP/1.1 200 OK\r\nLine-Folded-Header: hello there\r\n   \r\n \r\n\r\n", "hello there"),
        ("HTTP/1.1 200 OK\r\nLine-Folded-Header: hello  \r\n \r\n there\r\n\r\n", "hello  \r\n \r\n there"),
        ("HTTP/1.1 200 OK\r\nLine-Folded-Header:   \r\n \r\n \r\n\r\n", ""),
    ])
    func obsoleteLineFolding(_ input: String, _ expected: String) throws {
        // Forbidden by default...
        #expect(responseError(bytes(input), HTTPParserConfig(maxHeaders: 1)) == .headerName)
        // ...and accepted when enabled.
        let r = try complete(bytes(input), Self.folding)
        #expect(r.reason == "OK")
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "Line-Folded-Header")
        #expect(r.headers[0].value == slice(expected))
    }

    static let multipleSpaces = bytes("HTTP/1.1   200  OK\r\n\r\n")

    @Test func forbidResponseWithMultipleSpaceDelimiters() {
        #expect(responseError(Self.multipleSpaces) == .status)
    }

    @Test func allowResponseWithMultipleSpaceDelimiters() throws {
        let r = try complete(Self.multipleSpaces, HTTPParserConfig(maxHeaders: 4, allowMultipleSpacesInResponseStatusDelimiters: true))
        #expect(r.version == 1)
        #expect(r.code == 200)
        #expect(r.reason == "OK")
        #expect(r.headers.isEmpty)
    }

    @Test func forbidResponseWithWeirdWhitespaceDelimiters() {
        #expect(responseError(bytes("HTTP/1.1 200\rOK\r\n\r\n")) == .status)
    }

    @Test func stillForbidResponseWithWeirdWhitespaceDelimiters() {
        let config = HTTPParserConfig(maxHeaders: 4, allowMultipleSpacesInResponseStatusDelimiters: true)
        #expect(responseError(bytes("HTTP/1.1 200\rOK\r\n\r\n"), config) == .status)
    }

    @Test func responseWithSpacesInCode() {
        let config = HTTPParserConfig(maxHeaders: 4, allowMultipleSpacesInResponseStatusDelimiters: true)
        #expect(responseError(bytes("HTTP/1.1 99 200 OK\r\n\r\n"), config) == .status)
    }

    @Test func responseWithEmptyHeaderName() throws {
        let input = bytes("HTTP/1.1 200 OK\r\n: hello\r\nBread: baguette\r\n\r\n")
        #expect(responseError(input, HTTPParserConfig(maxHeaders: 2, allowSpacesAfterHeaderNameInResponses: true)) == .headerName)
        let r = try #require(try response(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInResponses: true)).value)
        #expect(r.headLength == 45)
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "Bread")
        #expect(r.headers[0].value == slice("baguette"))
    }

    @Test func responseWithInvalidCharBetweenHeaderNameAndColon() throws {
        let input = bytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Credentials") + [0xFF] + bytes("  : true\r\nBread: baguette\r\n\r\n")
        #expect(responseError(input, HTTPParserConfig(maxHeaders: 2, allowSpacesAfterHeaderNameInResponses: true)) == .headerName)
        let r = try #require(try response(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInResponses: true)).value)
        #expect(r.headLength == 79)
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "Bread")
    }

    @Test func ignoreHeaderLineWithMissingColonInResponse() throws {
        let input = bytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Credentials\r\nBread: baguette\r\n\r\n")
        #expect(responseError(input, HTTPParserConfig(maxHeaders: 2)) == .headerName)
        let r = try #require(try response(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInResponses: true)).value)
        #expect(r.headLength == 70)
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "Bread")
    }

    @Test func responseHeaderWithMissingColonWithFolding() throws {
        let input = bytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Credentials   \r\n hello\r\nBread: baguette\r\n\r\n")
        let lenient = HTTPParserConfig(maxHeaders: 2, allowSpacesAfterHeaderNameInResponses: true, allowObsoleteMultilineHeadersInResponses: true)
        #expect(responseError(input, lenient) == .headerName)
        let r = try #require(try response(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInResponses: true)).value)
        #expect(r.headLength == 81)
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "Bread")
    }

    @Test func responseHeaderWithNulInHeaderName() {
        let input = bytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Cred\0entials: hello\r\nBread: baguette\r\n\r\n")
        #expect(responseError(input, HTTPParserConfig(maxHeaders: 2)) == .headerName)
        #expect(responseError(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInResponses: true)) == .headerName)
    }

    @Test func headerWithCrInHeaderName() {
        let res = bytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Cred\rentials: hello\r\nBread: baguette\r\n\r\n")
        #expect(responseError(res, HTTPParserConfig(maxHeaders: 2)) == .headerName)
        #expect(responseError(res, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInResponses: true)) == .headerName)
        let req = bytes("GET / HTTP/1.1\r\nAccess-Control-Allow-Cred\rentials: hello\r\nBread: baguette\r\n\r\n")
        #expect(requestError(req, HTTPParserConfig(maxHeaders: 2)) == .headerName)
        #expect(requestError(req, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInRequests: true)) == .headerName)
    }

    @Test func headerWithNulInWhitespaceBeforeColon() {
        let res = bytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Credentials   \0: hello\r\nBread: baguette\r\n\r\n")
        #expect(responseError(res, HTTPParserConfig(maxHeaders: 2, allowSpacesAfterHeaderNameInResponses: true)) == .headerName)
        #expect(responseError(res, HTTPParserConfig(maxHeaders: 2, allowSpacesAfterHeaderNameInResponses: true, ignoreInvalidHeadersInResponses: true)) == .headerName)
        let req = bytes("GET / HTTP/1.1\r\nAccess-Control-Allow-Credentials   \0: hello\r\nBread: baguette\r\n\r\n")
        #expect(requestError(req, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInRequests: true)) == .headerName)
    }

    @Test func headerWithNulInValue() {
        let res = bytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Credentials: hell\0o\r\nBread: baguette\r\n\r\n")
        #expect(responseError(res, HTTPParserConfig(maxHeaders: 2)) == .headerValue)
        #expect(responseError(res, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInResponses: true)) == .headerValue)
        let req = bytes("GET / HTTP/1.1\r\nAccess-Control-Allow-Credentials: hell\0o\r\nBread: baguette\r\n\r\n")
        #expect(requestError(req, HTTPParserConfig(maxHeaders: 2)) == .headerValue)
        #expect(requestError(req, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInRequests: true)) == .headerValue)
    }

    @Test func headerWithInvalidCharInValue() throws {
        let res = bytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Credentials: hell\u{01}o\r\nBread: baguette\r\n\r\n")
        #expect(responseError(res, HTTPParserConfig(maxHeaders: 2)) == .headerValue)
        let r = try #require(try response(res, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInResponses: true)).value)
        #expect(r.headLength == 78)
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "Bread")
        #expect(r.headers[0].value == slice("baguette"))

        let req = bytes("GET / HTTP/1.1\r\nAccess-Control-Allow-Credentials: hell\u{01}o\r\nBread: baguette\r\n\r\n")
        #expect(requestError(req, HTTPParserConfig(maxHeaders: 2)) == .headerValue)
        let q = try #require(try request(req, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInRequests: true)).value)
        #expect(q.headLength == 77)
        #expect(q.method == "GET")
        #expect(q.path == "/")
        #expect(q.headers.count == 1)
        #expect(q.headers[0].name == "Bread")
    }

    @Test func headerWithInvalidCharInValueWithFolding() throws {
        let res = bytes("HTTP/1.1 200 OK\r\nAccess-Control-Allow-Credentials: hell\u{01}o  \n world!\r\nBread: baguette\r\n\r\n")
        #expect(responseError(res, HTTPParserConfig(maxHeaders: 2)) == .headerValue)
        let r = try #require(try response(res, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInResponses: true)).value)
        #expect(r.headLength == 88)
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "Bread")

        let req = bytes("GET / HTTP/1.1\r\nAccess-Control-Allow-Credentials: hell\u{01}o  \n world!\r\nBread: baguette\r\n\r\n")
        #expect(requestError(req, HTTPParserConfig(maxHeaders: 2)) == .headerValue)
        let q = try #require(try request(req, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInRequests: true)).value)
        #expect(q.headLength == 87)
        #expect(q.headers.count == 1)
        #expect(q.headers[0].name == "Bread")
    }

    static let spaceBeforeFirstHeader = bytes("HTTP/1.1 200 OK\r\n Space-Before-Header: hello there\r\n\r\n")

    @Test func forbidResponseWithSpaceBeforeFirstHeader() {
        #expect(responseError(Self.spaceBeforeFirstHeader, HTTPParserConfig(maxHeaders: 1)) == .headerName)
    }

    @Test func allowResponseWithSpaceBeforeFirstHeader() throws {
        let r = try complete(Self.spaceBeforeFirstHeader, HTTPParserConfig(maxHeaders: 1, allowSpaceBeforeFirstHeaderName: true))
        #expect(r.reason == "OK")
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "Space-Before-Header")
        #expect(r.headers[0].value == slice("hello there"))
    }

    @Test func noSpaceAfterColon() throws {
        let r = try complete(bytes("HTTP/1.1 200 OK\r\nfoo:bar\r\n\r\n"), HTTPParserConfig(maxHeaders: 1))
        #expect(r.headLength == 28)
        #expect(r.headers[0].name == "foo")
        #expect(r.headers[0].value == slice("bar"))
    }
}
