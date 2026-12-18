# Test-parity exceptions

Per [RFC-0002](https://github.com/bare-swift/bare-swift/blob/main/rfcs/0002-test-parity-policy.md), this file documents where the Swift test suite differs from upstream.

## Source: `httparse` (Rust crate), `src/lib.rs` `mod tests`

httparse keeps its tests inline as `req!` and `res!` macro cases plus plain `#[test]` functions. There are no fixture files, so the cases are ported one-to-one into `Tests/HTTPParseTests/` under the same names, converted to camelCase. Every upstream case is ported, with these differences:

1. **Partial results carry no fields.** On `Status::Partial`, httparse still fills in the method, path, version and any headers it has already parsed. `HTTPParser` returns `.partial` with no payload, so callers parse again once more bytes arrive. `test_request_partial_parses_headers_as_much_as_it_can` and its response twin therefore check only for `.partial`.
2. **`test_all_utf8_char_in_paths` checks the 4-byte case on a sample.** All 2-byte and 3-byte sequences are still checked exhaustively, which is about 540k cases. Upstream also checks every 4-byte sequence that starts with 0xF0 or higher, which is 33.5M cases and is already skipped under Miri. Here every lead byte from 0xF0 through 0xFF is paired with continuation bytes taken from each boundary of the valid ranges, which comes to 8,192 cases.
3. **Header buffer size.** httparse's tests pass a fixed `[EMPTY_HEADER; N]` array. Here N becomes `HTTPParserConfig.maxHeaders`, with the same N as upstream (4, or the per-test 0, 1 or 2).
4. **`test_method_within_buffer`** checks that `&str` points into the input buffer. The Swift test checks the same zero-copy property on header values, which are `ArraySlice<UInt8>` views of the input. Method, path and reason are returned as `String`.

Two tests were added that have no upstream counterpart: `requestTooManyHeaders` and `slicedInputOffsetsAreRelative`.
