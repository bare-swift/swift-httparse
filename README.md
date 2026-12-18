# swift-httparse

A push-style parser for HTTP/1.x request and response heads, translated from the Rust [`httparse`](https://crates.io/crates/httparse) crate. It's Sendable and Foundation-free.

Part of the [bare-swift](https://github.com/bare-swift) ecosystem.

## Install

```swift
.package(url: "https://github.com/bare-swift/swift-httparse.git", from: "0.1.0")
```

```swift
.product(name: "HTTPParse", package: "swift-httparse")
```

## Usage

```swift
import HTTPParse

let parser = HTTPParser()
var buffer: [UInt8] = []   // append bytes as they arrive from the socket

switch try parser.parseRequest(buffer) {
case .complete(let head):
    print(head.method, head.path, "HTTP/1.\(head.version)")
    for header in head.headers {
        print(header.name, header.valueString ?? "<binary>")
    }
    let body = buffer[head.headLength...]
case .partial:
    break // need more bytes; parse again from the start of the buffer
}

// Responses, header blocks and chunked bodies:
let res = try parser.parseResponse(Array("HTTP/1.1 204 No Content\r\n\r\n".utf8))
let size = try HTTPParser.parseChunkSize(Array("1a;ext=1\r\n".utf8))  // .complete(length: 10, size: 26)
```

Incomplete input is never an error. The parser returns `.partial`, and a thrown `HTTPParseError` means the bytes can never become a valid head. Header values are `ArraySlice<UInt8>` views into your buffer, so they are not copied.

To accept the non-conforming messages that real servers send, use `HTTPParserConfig`. Every option there is off by default, as in httparse.

```swift
let lenient = HTTPParser(config: HTTPParserConfig(
    maxHeaders: 64,
    allowObsoleteMultilineHeadersInResponses: true,
    ignoreInvalidHeadersInResponses: true
))
```

## Scope

- HTTP/1.0 and HTTP/1.1 message heads, chunk-size lines and header blocks.
- No I/O, no body decoding, and no header semantics. Pair it with [swift-range](https://github.com/bare-swift/swift-range), [swift-conditional](https://github.com/bare-swift/swift-conditional), [swift-cookie](https://github.com/bare-swift/swift-cookie) and the other header packages.
- httparse's SIMD fast paths aren't ported. The parser is a straightforward byte-table scanner.

## License

Apache 2.0 with LLVM exception. See [LICENSE](./LICENSE) and [NOTICE](./NOTICE).
