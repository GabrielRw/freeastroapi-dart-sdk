## 0.2.0

- Sync with the production API (144 operations, 983 schemas).
- Add KP horary: `vedic.kpHorary` (chart from a 1-249 number) and `vedic.kpHoraryTable` (the 249 divisions).
- **Type change:** `house` in `v1_transits_calculate` transit planets is now `int?` (was `int`), as the API can return `null`.
- Add `second` to most Vedic v1 requests.
- Add `orb_policy` to transit timeline metadata and `day_start` to the KP ruling planets.
- Add `lang` to the bulk daily horoscope; `locale` is now a deprecated alias.

## 0.1.0

- Initial release: a typed method for each of the 142 operations in the
  FreeAstroAPI OpenAPI document, grouped like the TypeScript and Python SDKs
  (`client.natal.calculate`, `client.vedic.panchang`,
  `client.western.progressions.secondary`...). The latest API version gets
  the plain name and older versions a `V1`/`V2` suffix.
- Typed responses for every operation: each JSON response decodes into a
  generated model (976 component schemas), the progression endpoints into the
  chart or table model they answered with, SVG/PNG chart renders and the
  report PDF into `FreeAstroContent`.
- Lenient response decoding: a missing or `null` required field takes an empty
  value of its type instead of throwing, unknown fields are kept in
  `additionalProperties`, and unknown enum values decode as plain strings or
  extension-type values. Request models keep their required parameters.
- Typed errors: authentication, permission, not found, validation, conflict,
  rate limit, server, connection, timeout, aborted and decode exceptions, all
  carrying the status code, body, error `code`, request id and the body as the
  spec's `ErrorResponse` (`errorResponse`).
- One retry policy shared with the other FreeAstroAPI SDKs: up to 2 retries
  with exponential backoff (0.5 s doubling to 8 s, full jitter); 429 retried
  for every operation, honouring `Retry-After` and `retry_after_ms` up to
  30 s; 408/500/502/503/504, network errors and timeouts retried for every
  operation except those in `freeAstroSideEffectingOperations`, which need an
  idempotency key or `RequestOptions(retry: true)`; other 4xx never retried.
- Per-attempt timeouts and cancellation that abort the underlying request.
- Works on every platform, including the web (no `dart:io` in the library).
  On the web the `x-freeastro-client` identification header is off by default
  (`sendClientHeaders: false`); the API allows it in CORS from the next
  backend release, after which web apps can pass `sendClientHeaders: true`.
