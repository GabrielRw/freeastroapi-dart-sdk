## 0.1.0

- Initial release: a typed method for each of the 142 operations in the
  FreeAstroAPI OpenAPI document, grouped like the TypeScript and Python SDKs
  (`client.natal.calculate`, `client.vedic.panchang`,
  `client.western.progressions.secondary`...). The latest API version gets
  the plain name and older versions a `V1`/`V2` suffix.
- Generated models with `fromJson`/`toJson`, forward-compatible
  `additionalProperties`, extension-type enums and discriminated unions.
- Retries with exponential backoff and jitter on 429 (all methods) and on
  408/5xx/network errors for replay-safe requests, honouring `Retry-After`.
- Per-attempt timeouts and cancellation that abort the underlying request.
- Typed exceptions: authentication, permission, not found, validation,
  conflict, rate limit, server, connection, timeout, aborted and decode errors,
  all carrying the status code, body and request id.
- SVG/PNG chart renders returned as `FreeAstroContent`; text and binary
  responses as `String` and `Uint8List`.
- Works on every platform, including the web (no `dart:io` in the library).
