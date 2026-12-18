// SPDX-License-Identifier: Apache-2.0
// Ported from httparse src/lib.rs `mod tests` (req! cases and request fns).

import Testing
@testable import HTTPParse

@Suite("Requests (httparse req! vectors)")
struct RequestTests {
    /// Asserts a complete parse that consumed the whole input.
    func complete(_ input: [UInt8], _ config: HTTPParserConfig = HTTPParserConfig(maxHeaders: upstreamHeaderCount)) throws -> HTTPRequestHead {
        let status = try request(input, config)
        let head = try #require(status.value)
        #expect(head.headLength == input.count)
        return head
    }

    @Test func requestSimple() throws {
        let r = try complete(bytes("GET / HTTP/1.1\r\n\r\n"))
        #expect(r.method == "GET")
        #expect(r.path == "/")
        #expect(r.version == 1)
        #expect(r.headers.isEmpty)
    }

    @Test func requestSimpleWithQueryParams() throws {
        let r = try complete(bytes("GET /thing?data=a HTTP/1.1\r\n\r\n"))
        #expect(r.method == "GET")
        #expect(r.path == "/thing?data=a")
        #expect(r.version == 1)
        #expect(r.headers.isEmpty)
    }

    @Test func requestSimpleWithWhatwgQueryParams() throws {
        let r = try complete(bytes("GET /thing?data=a^ HTTP/1.1\r\n\r\n"))
        #expect(r.path == "/thing?data=a^")
    }

    @Test func requestHeaders() throws {
        let r = try complete(bytes("GET / HTTP/1.1\r\nHost: foo.com\r\nCookie: \r\n\r\n"))
        #expect(r.headers.count == 2)
        #expect(r.headers[0].name == "Host")
        #expect(r.headers[0].value == slice("foo.com"))
        #expect(r.headers[1].name == "Cookie")
        #expect(r.headers[1].value.isEmpty)
    }

    @Test func requestHeadersOptionalWhitespace() throws {
        let r = try complete(bytes("GET / HTTP/1.1\r\nHost: \tfoo.com\t \r\nCookie: \t \r\n\r\n"))
        #expect(r.headers.count == 2)
        #expect(r.headers[0].name == "Host")
        #expect(r.headers[0].value == slice("foo.com"))
        #expect(r.headers[1].name == "Cookie")
        #expect(r.headers[1].value.isEmpty)
    }

    @Test func requestHeaderValueHtabShort() throws {
        let r = try complete(bytes("GET / HTTP/1.1\r\nUser-Agent: some\tagent\r\n\r\n"))
        #expect(r.headers.count == 1)
        #expect(r.headers[0].name == "User-Agent")
        #expect(r.headers[0].value == slice("some\tagent"))
    }

    @Test func requestHeaderValueHtabMed() throws {
        let r = try complete(bytes("GET / HTTP/1.1\r\nUser-Agent: 1234567890some\tagent\r\n\r\n"))
        #expect(r.headers[0].value == slice("1234567890some\tagent"))
    }

    @Test func requestHeaderValueHtabLong() throws {
        let r = try complete(bytes("GET / HTTP/1.1\r\nUser-Agent: 1234567890some\t1234567890agent1234567890\r\n\r\n"))
        #expect(r.headers[0].value == slice("1234567890some\t1234567890agent1234567890"))
    }

    @Test func requestHeaderNoSpaceAfterColon() throws {
        let r = try complete(bytes("GET / HTTP/1.1\r\nUser-Agent:omg-no-space1234567890some1234567890agent1234567890\r\n\r\n"))
        #expect(r.headers[0].name == "User-Agent")
        #expect(r.headers[0].value == slice("omg-no-space1234567890some1234567890agent1234567890"))
    }

    @Test func requestHeadersMax() throws {
        let r = try complete(bytes("GET / HTTP/1.1\r\nA: A\r\nB: B\r\nC: C\r\nD: D\r\n\r\n"))
        #expect(r.headers.count == upstreamHeaderCount)
    }

    @Test func requestTooManyHeaders() {
        #expect(requestError(bytes("GET / HTTP/1.1\r\nA: A\r\nB: B\r\nC: C\r\nD: D\r\nE: E\r\n\r\n")) == .tooManyHeaders)
    }

    @Test func requestMultibyte() throws {
        let value: [UInt8] = [0xE3, 0x81, 0xB2, 0xE3] + bytes("/1.0")
        let input = bytes("GET / HTTP/1.1\r\nHost: foo.com\r\nUser-Agent: ") + value + bytes("\r\n\r\n")
        let r = try complete(input)
        #expect(r.headers.count == 2)
        #expect(r.headers[0].value == slice("foo.com"))
        #expect(r.headers[1].name == "User-Agent")
        #expect(r.headers[1].value == value[...])
        #expect(r.headers[1].valueString == nil) // truncated UTF-8 sequence
    }

    @Test(arguments: ["G", "GE", "GET", "GET ", "GET / HTTP/1.1\r\n\r", "GET / HTTP/1.", "GET /", "GET / "])
    func requestPartial(_ input: String) throws {
        #expect(try request(bytes(input)) == .partial)
    }

    @Test func requestPartialParsesHeadersAsMuchAsItCan() throws {
        // httparse also fills in the fields it has seen so far; this port
        // reports `.partial` only (see Tests/Vectors/EXCEPTIONS.md).
        #expect(try request(bytes("GET / HTTP/1.1\r\nHost: yolo\r\n")) == .partial)
    }

    @Test func requestNewlines() throws {
        _ = try complete(bytes("GET / HTTP/1.1\nHost: foo.bar\n\n"))
    }

    @Test func requestEmptyLinesPrefix() throws {
        let r = try complete(bytes("\r\n\r\nGET / HTTP/1.1\r\n\r\n"))
        #expect(r.method == "GET")
        #expect(r.path == "/")
        #expect(r.version == 1)
    }

    @Test func requestEmptyLinesPrefixLfOnly() throws {
        let r = try complete(bytes("\n\nGET / HTTP/1.1\n\n"))
        #expect(r.method == "GET")
        #expect(r.path == "/")
    }

    @Test func requestPathBackslash() throws {
        let r = try complete(bytes("\n\nGET /\\?wayne\\=5 HTTP/1.1\n\n"))
        #expect(r.path == "/\\?wayne\\=5")
    }

    @Test func requestWithInvalidTokenDelimiter() {
        #expect(requestError(bytes("GET\n/ HTTP/1.1\r\nHost: foo.bar\r\n\r\n")) == .token)
    }

    @Test func requestWithInvalidButShortVersion() {
        #expect(requestError(bytes("GET / HTTP/1!")) == .version)
    }

    @Test func requestWithEmptyMethod() {
        #expect(requestError(bytes(" / HTTP/1.1\r\n\r\n")) == .token)
    }

    @Test func requestWithEmptyPath() {
        #expect(requestError(bytes("GET  HTTP/1.1\r\n\r\n")) == .token)
    }

    @Test func requestWithEmptyMethodAndPath() {
        #expect(requestError(bytes("  HTTP/1.1\r\n\r\n")) == .token)
    }

    @Test func partialPermutations() throws {
        let full = bytes("GET / HTTP/1.1\r\n\r\n")
        for i in 0..<full.count {
            #expect(try request(Array(full[..<i])) == .partial, "prefix length \(i)")
        }
    }

    @Test func forbidRequestWithWhitespaceBetweenHeaderNameAndColon() {
        let input = bytes("GET / HTTP/1.1\r\nHost : localhost\r\n\r\n")
        #expect(requestError(input, HTTPParserConfig(maxHeaders: 1)) == .headerName)
    }

    @Test func ignoreHeaderLineWithWhitespacesAfterHeaderNameInRequest() throws {
        let input = bytes("GET / HTTP/1.1\r\nHost : localhost\r\n\r\n")
        let r = try request(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInRequests: true))
        #expect(r.value?.headLength == 36)
    }

    @Test func forbidRequestWithMultipleSpaceDelimiters() {
        #expect(requestError(bytes("GET  /    HTTP/1.1\r\n\r\n")) == .token)
    }

    @Test func allowRequestWithMultipleSpaceDelimiters() throws {
        let input = bytes("GET  /    HTTP/1.1\r\n\r\n")
        let r = try complete(input, HTTPParserConfig(maxHeaders: 4, allowMultipleSpacesInRequestLineDelimiters: true))
        #expect(r.method == "GET")
        #expect(r.path == "/")
        #expect(r.version == 1)
        #expect(r.headers.isEmpty)
    }

    @Test func forbidRequestWithWeirdWhitespaceDelimiters() {
        #expect(requestError(bytes("GET\r/\rHTTP/1.1\r\n\r\n")) == .token)
    }

    @Test func stillForbidRequestWithWeirdWhitespaceDelimiters() {
        let config = HTTPParserConfig(maxHeaders: 4, allowMultipleSpacesInRequestLineDelimiters: true)
        #expect(requestError(bytes("GET\r/\rHTTP/1.1\r\n\r\n"), config) == .token)
    }

    @Test func requestWithMultipleSpacesAndBadPath() {
        let config = HTTPParserConfig(maxHeaders: 4, allowMultipleSpacesInRequestLineDelimiters: true)
        #expect(requestError(bytes("GET   /foo ohno HTTP/1.1\r\n\r\n"), config) == .version)
    }

    @Test func requestWithDelInPath() {
        let config = HTTPParserConfig(maxHeaders: 4, allowMultipleSpacesInRequestLineDelimiters: true)
        let input = bytes("GET   /foo") + [0x7F] + bytes("ohno HTTP/1.1\r\n\r\n")
        #expect(requestError(input, config) == .token)
    }

    @Test func requestWithEmptyHeaderName() throws {
        let input = bytes("GET / HTTP/1.1\r\n: hello\r\nBread: baguette\r\n\r\n")
        #expect(requestError(input, HTTPParserConfig(maxHeaders: 2)) == .headerName)
        let r = try request(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInRequests: true))
        #expect(r.value?.headLength == 44)
    }

    @Test func requestWithWhitespaceBetweenHeaderNameAndColon() {
        let input = bytes("GET / HTTP/1.1\r\nAccess-Control-Allow-Credentials  : true\r\nBread: baguette\r\n\r\n")
        // Response-only leniency options do not apply to requests.
        #expect(requestError(input, HTTPParserConfig(maxHeaders: 2, allowSpacesAfterHeaderNameInResponses: true)) == .headerName)
        #expect(requestError(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInResponses: true)) == .headerName)
    }

    @Test func requestWithInvalidCharBetweenHeaderNameAndColon() throws {
        let input = bytes("GET / HTTP/1.1\r\nAccess-Control-Allow-Credentials") + [0xFF] + bytes("  : true\r\nBread: baguette\r\n\r\n")
        #expect(requestError(input, HTTPParserConfig(maxHeaders: 2)) == .headerName)
        let r = try request(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInRequests: true))
        #expect(r.value?.headLength == 78)
    }

    @Test func ignoreHeaderLineWithMissingColonInRequest() throws {
        let input = bytes("GET / HTTP/1.1\r\nAccess-Control-Allow-Credentials\r\nBread: baguette\r\n\r\n")
        #expect(requestError(input, HTTPParserConfig(maxHeaders: 2)) == .headerName)
        let r = try request(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInRequests: true))
        #expect(r.value?.headLength == 69)
    }

    @Test func requestHeaderWithMissingColonWithFolding() throws {
        let input = bytes("GET / HTTP/1.1\r\nAccess-Control-Allow-Credentials   \r\n hello\r\nBread: baguette\r\n\r\n")
        #expect(requestError(input, HTTPParserConfig(maxHeaders: 2)) == .headerName)
        let r = try request(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInRequests: true))
        #expect(r.value?.headLength == 80)
    }

    @Test func requestHeaderWithNulInHeaderName() {
        let input = bytes("GET / HTTP/1.1\r\nAccess-Control-Allow-Cred\0entials: hello\r\nBread: baguette\r\n\r\n")
        #expect(requestError(input, HTTPParserConfig(maxHeaders: 2)) == .headerName)
        #expect(requestError(input, HTTPParserConfig(maxHeaders: 2, ignoreInvalidHeadersInRequests: true)) == .headerName)
    }

    @Test func methodWithinBuffer() throws {
        // httparse checks the method &str points into the input buffer. The
        // Swift equivalent: header values are slices of the caller's buffer.
        let input = bytes("GET / HTTP/1.1\r\nHost: a\r\n\r\n")[...]
        let r = try #require(try HTTPParser(config: HTTPParserConfig(maxHeaders: 1)).parseRequest(input).value)
        #expect(r.method == "GET")
        let value = r.headers[0].value
        #expect(value.startIndex >= input.startIndex && value.endIndex <= input.endIndex)
        #expect(input[value.startIndex..<value.endIndex] == value)
    }

    @Test func requestWithLeadingSpace() {
        #expect(requestError(bytes(" GET / HTTP/1.1\r\nfoo:bar\r\n\r\n"), HTTPParserConfig(maxHeaders: 1)) == .token)
    }

    @Test func requestWithInvalidMethod() {
        #expect(requestError(bytes("P()ST / HTTP/1.1\r\nfoo:bar\r\n\r\n"), HTTPParserConfig(maxHeaders: 1)) == .token)
    }

    @Test func utf8InPathOk() throws {
        let input = bytes("GET /test?post=I\u{2019}msorryIforkedyou HTTP/1.1\r\nHost: example.org\r\n\r\n")
        let r = try #require(try request(input, HTTPParserConfig(maxHeaders: 1)).value)
        #expect(r.headLength == 67)
        #expect(r.method == "GET")
        #expect(r.path == "/test?post=I\u{2019}msorryIforkedyou")
        #expect(r.headers[0].name == "Host")
        #expect(r.headers[0].value == slice("example.org"))
    }

    @Test func badUtf8InPath() {
        let input = bytes("GET /test?post=I") + [0xE2] + bytes("msorryIforkedyou HTTP/1.1\r\nHost: example.org\r\n\r\n")
        #expect(requestError(input, HTTPParserConfig(maxHeaders: 1)) == .token)
    }

    @Test func slicedInputOffsetsAreRelative() throws {
        // Not upstream: headLength counts from the slice's startIndex.
        let full = bytes("xxxxGET / HTTP/1.1\r\n\r\nbody")
        let r = try #require(try HTTPParser().parseRequest(full[4...]).value)
        #expect(r.headLength == 18)
    }
}
