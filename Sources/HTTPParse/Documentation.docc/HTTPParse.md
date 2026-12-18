# ``HTTPParse``

A push-style HTTP/1.x request and response head parser, translated from the Rust `httparse` crate. It's Sendable and Foundation-free.

## Overview

`HTTPParse` turns the bytes at the start of an HTTP/1.0 or HTTP/1.1 message into a request line or status line plus header fields. It does no I/O and keeps no state between calls. You hand it whatever bytes you have, and it either returns the parsed head or tells you more bytes are needed.

```swift
import HTTPParse

let parser = HTTPParser()
let buffer = Array("GET /index.html HTTP/1.1\r\nHost: example.com\r\n\r\n".utf8)

switch try parser.parseRequest(buffer) {
case .complete(let head):
    print(head.method, head.path)          // GET /index.html
    print(head.headers[0].name)            // Host
    let body = buffer[head.headLength...]  // bytes after the head
case .partial:
    break // read more bytes, then call parseRequest again
}
```

Header values are slices of your buffer (`ArraySlice<UInt8>`), so parsing makes no copies of them. Names, methods, paths and reason phrases are validated and returned as `String`.

Parsing is strict by default. ``HTTPParserConfig`` turns on the same leniency options that httparse's `ParserConfig` offers, such as obsolete line folding in responses or skipping malformed header lines.

## Topics

### Parsing

- ``HTTPParser``
- ``HTTPParserConfig``
- ``ParseStatus``

### Results

- ``HTTPRequestHead``
- ``HTTPResponseHead``
- ``HTTPHeader``
- ``HTTPHeaderBlock``
- ``HTTPChunkSize``

### Errors

- ``HTTPParseError``
