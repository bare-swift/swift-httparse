// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception

@testable import HTTPParse

/// httparse's tests size the header buffer at 4 (`NUM_OF_HEADERS`).
let upstreamHeaderCount = 4

func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }

func slice(_ s: String) -> ArraySlice<UInt8> { Array(s.utf8)[...] }

func request(
    _ input: [UInt8],
    _ config: HTTPParserConfig = HTTPParserConfig(maxHeaders: upstreamHeaderCount)
) throws(HTTPParseError) -> ParseStatus<HTTPRequestHead> {
    try HTTPParser(config: config).parseRequest(input)
}

func response(
    _ input: [UInt8],
    _ config: HTTPParserConfig = HTTPParserConfig(maxHeaders: upstreamHeaderCount)
) throws(HTTPParseError) -> ParseStatus<HTTPResponseHead> {
    try HTTPParser(config: config).parseResponse(input)
}

func requestError(
    _ input: [UInt8],
    _ config: HTTPParserConfig = HTTPParserConfig(maxHeaders: upstreamHeaderCount)
) -> HTTPParseError? {
    do {
        _ = try request(input, config)
        return nil
    } catch {
        return error
    }
}

func responseError(
    _ input: [UInt8],
    _ config: HTTPParserConfig = HTTPParserConfig(maxHeaders: upstreamHeaderCount)
) -> HTTPParseError? {
    do {
        _ = try response(input, config)
        return nil
    } catch {
        return error
    }
}

func chunk(_ input: [UInt8]) -> Result<ParseStatus<HTTPChunkSize>, HTTPParseError> {
    Result { () throws(HTTPParseError) in try HTTPParser.parseChunkSize(input) }
}
