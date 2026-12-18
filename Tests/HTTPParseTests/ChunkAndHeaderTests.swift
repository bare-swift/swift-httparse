// SPDX-License-Identifier: Apache-2.0
// Ported from httparse src/lib.rs `mod tests` (chunk size, UTF-8 paths) and
// the `parse_headers` doc example.

import Testing
@testable import HTTPParse

@Suite("Chunk sizes, header blocks, UTF-8 paths")
struct ChunkAndHeaderTests {
    func done(_ length: Int, _ size: UInt64) -> Result<ParseStatus<HTTPChunkSize>, HTTPParseError> {
        .success(.complete(HTTPChunkSize(length: length, size: size)))
    }

    let partial = Result<ParseStatus<HTTPChunkSize>, HTTPParseError>.success(.partial)
    let invalid = Result<ParseStatus<HTTPChunkSize>, HTTPParseError>.failure(.invalidChunkSize)

    @Test func chunkSize() {
        #expect(chunk(bytes("0\r\n")) == done(3, 0))
        #expect(chunk(bytes("12\r\nchunk")) == done(4, 18))
        #expect(chunk(bytes("3086d\r\n")) == done(7, 198765))
        #expect(chunk(bytes("3735AB1;foo bar*\r\n")) == done(18, 57891505))
        #expect(chunk(bytes("3735ab1 ; baz \r\n")) == done(16, 57891505))
        #expect(chunk(bytes("5;foo\nbar\r\n")) == invalid)
        #expect(chunk(bytes("77a65\r")) == partial)
        #expect(chunk(bytes("ab")) == partial)
        #expect(chunk(bytes("567f8a\rfoo")) == invalid)
        #expect(chunk(bytes("567xf8a\r\n")) == invalid)
        #expect(chunk(bytes("ffffffffffffffff\r\n")) == done(18, UInt64.max))
        #expect(chunk(bytes("1ffffffffffffffff\r\n")) == invalid)
        #expect(chunk(bytes("Affffffffffffffff\r\n")) == invalid)
        #expect(chunk(bytes("fffffffffffffffff\r\n")) == invalid)
    }

    @Test func chunkSizeRequiresHexDigit() {
        #expect(chunk([]) == partial)
        #expect(chunk(bytes("\r\n")) == invalid)
        #expect(chunk(bytes(";ext\r\n")) == invalid)
        #expect(chunk(bytes(" \r\n")) == invalid)
        #expect(chunk(bytes("\t")) == invalid)
        #expect(chunk(bytes("0;ext\r\n")) == done(7, 0))
    }

    @Test func parseHeadersDocExample() throws {
        let block = try #require(try HTTPParser.parseHeaders(bytes("Host: foo.bar\nAccept: */*\n\nblah blah"), maxHeaders: 4).value)
        #expect(block.length == 27)
        #expect(block.headers == [
            HTTPHeader(name: "Host", value: slice("foo.bar")),
            HTTPHeader(name: "Accept", value: slice("*/*")),
        ])
    }

    @Test func parseHeadersPartialAndTooMany() throws {
        #expect(try HTTPParser.parseHeaders(bytes("Host: foo.bar\r\n")) == .partial)
        #expect(throws: HTTPParseError.tooManyHeaders) {
            try HTTPParser.parseHeaders(bytes("A: 1\r\nB: 2\r\n\r\n"), maxHeaders: 1)
        }
    }

    @Test func errorDescriptions() {
        #expect(HTTPParseError.token.description == "invalid token")
        #expect(HTTPParseError.tooManyHeaders.description == "too many headers")
    }

    // test_all_utf8_char_in_paths: every 2- and 3-byte sequence of
    // non-ASCII bytes in a path either parses (valid UTF-8) or fails with
    // `.token`. The 4-byte space (33M cases) is sampled; see EXCEPTIONS.md.
    func checkPath(_ seq: [UInt8]) -> Bool {
        let line = bytes("GET /") + seq + bytes(" HTTP/1.1\r\n\r\n")
        let parser = HTTPParser(config: HTTPParserConfig(maxHeaders: 4, allowMultipleSpacesInRequestLineDelimiters: true))
        let isValid = String(decoding: seq, as: UTF8.self).utf8.elementsEqual(seq)
        do {
            let status = try parser.parseRequest(line)
            return isValid && status.value?.headLength == 18 + seq.count
        } catch {
            return !isValid && error == .token
        }
    }

    @Test func allUtf8CharsInPathsTwoAndThreeBytes() {
        var failures = 0
        for i in 128..<256 {
            for j in 128..<256 {
                if !checkPath([UInt8(i), UInt8(j)]) { failures += 1 }
                guard i >= 0xE0 else { continue }
                for k in 128..<256 where !checkPath([UInt8(i), UInt8(j), UInt8(k)]) {
                    failures += 1
                }
            }
        }
        #expect(failures == 0)
    }

    @Test func allUtf8CharsInPathsFourBytesSampled() {
        var failures = 0
        // Every lead byte 0xF0...0xFF, with continuation bytes drawn from each
        // boundary region (below, at and above the valid ranges).
        let tails: [UInt8] = [0x80, 0x8F, 0x90, 0x9F, 0xA0, 0xBF, 0xC0, 0xFF]
        for i in 0xF0..<0x100 {
            for j in tails {
                for k in tails {
                    for l in tails where !checkPath([UInt8(i), j, k, l]) {
                        failures += 1
                    }
                }
            }
        }
        #expect(failures == 0)
    }
}
