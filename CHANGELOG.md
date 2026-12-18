# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-18

### Added
- `HTTPParser`: a push-style HTTP/1.0 and HTTP/1.1 head parser translated from the Rust `httparse` crate. Each call returns `.complete(head)` or `.partial`, or throws `HTTPParseError`.
  - `parseRequest(_:)` returns `HTTPRequestHead`, with the method, path, minor version, headers and head length.
  - `parseResponse(_:)` returns `HTTPResponseHead`, with the minor version, code, reason, headers and head length.
  - `HTTPParser.parseHeaders(_:maxHeaders:)` parses a standalone header block, such as chunked trailers.
  - `HTTPParser.parseChunkSize(_:)` parses a chunk-size line, skipping extensions. It enforces the RFC 9112 rule of at least one hex digit and rejects a bare LF inside an extension.
- `HTTPParserConfig` mirrors httparse's `ParserConfig`. It adds `maxHeaders` and these leniency options: multiple spaces in the request line or status line, whitespace before a colon in responses, obsolete line folding in responses, whitespace before the first header, and ignoring invalid header lines in requests or responses.
- Header values are zero-copy `ArraySlice<UInt8>` views of the input. `valueString` decodes a value as UTF-8.
- All of httparse's inline test cases are ported. Deviations are listed in `Tests/Vectors/EXCEPTIONS.md`.
