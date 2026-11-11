# freeastroapi

[![pub package](https://img.shields.io/pub/v/freeastroapi.svg)](https://pub.dev/packages/freeastroapi)
[![CI](https://github.com/GabrielRw/freeastroapi-dart-sdk/actions/workflows/ci.yml/badge.svg)](https://github.com/GabrielRw/freeastroapi-dart-sdk/actions/workflows/ci.yml)

Official Dart and Flutter client for [FreeAstroAPI](https://www.freeastroapi.com):
natal charts, synastry, transits, progressions, Vedic astrology (panchang,
dashas, kundli matching), Chinese BaZi, horoscopes, moon phases, numerology and
more. Pure Dart on top of `package:http`, so it runs on iOS, Android, web,
macOS, Windows, Linux and the server.

> [!WARNING]
> **Never ship your API key inside a mobile or web app.** Anything in an app
> binary or a JavaScript bundle can be extracted in minutes, and a leaked key
> spends your quota. Call FreeAstroAPI from your own backend (a Dart server,
> Cloud Function, etc.), or put a small proxy in front of it that adds the
> `x-api-key` header, and point the client at that proxy with `baseUrl`.
> Embedding the key is only acceptable for local prototypes.

## Install

```sh
dart pub add freeastroapi
# or, in a Flutter app
flutter pub add freeastroapi
```

Requires Dart 3.4 or later (Flutter 3.22 or later).

## Quick start

```dart
import 'package:freeastroapi/freeastroapi.dart';

Future<void> main() async {
  final client = FreeAstro(apiKey: 'YOUR_API_KEY'); // server side only
  final cities = await client.geo.search(q: 'Paris', limit: 3);
  print(cities.results.first.timezone); // Europe/Paris
  client.close();
}
```

`FreeAstro` accepts `apiKey`, `baseUrl` (default `https://api.freeastroapi.com`),
`timeout` (per attempt, default 30 s), `maxRetries` (default 2), `httpClient`
(any `package:http` client, for example `RetryClient`, `cupertino_http` or a
`MockClient` in tests) and extra `headers`.

## Examples

### Natal chart

```dart
final chart = await client.natal.calculate(const NatalChartRequest(
  year: 1990,
  month: 6,
  day: 15,
  hour: 14,
  minute: 30,
  city: 'Paris',
));

final sun = await client.western.signs.sun(
  const NatalChartRequest(year: 1990, month: 6, day: 15, city: 'Paris'),
);
print('${sun.sign} ${sun.degree}'); // Gemini 24.1...
```

### Vedic panchang

```dart
final panchang = await client.vedic.panchang(const PanchangRequestV2(
  year: 2026,
  month: 1,
  day: 14,
  hour: 6,
  minute: 0,
  city: 'Delhi',
));
print('Sunrise ${panchang.sunrise}, sunset ${panchang.sunset}');
```

### Geo search

```dart
final cities = await client.geo.search(q: 'Jingzhou, Hubei', limit: 5);
for (final city in cities.results) {
  print('${city.name} (${city.country}) ${city.lat}, ${city.lng} ${city.timezone}');
}
```

### Flutter

Create one client for the app (for example in a provider or a top-level
variable) and point it at your backend proxy:

```dart
import 'package:flutter/material.dart';
import 'package:freeastroapi/freeastroapi.dart';

// Your proxy adds the real x-api-key; the app only knows a per-user token.
final astro = FreeAstro(
  apiKey: 'app-session-token',
  baseUrl: 'https://astro-proxy.example.com',
);

class MoonPhaseCard extends StatefulWidget {
  const MoonPhaseCard({super.key});

  @override
  State<MoonPhaseCard> createState() => _MoonPhaseCardState();
}

class _MoonPhaseCardState extends State<MoonPhaseCard> {
  late final Future<MoonPhaseResponse> _moon = astro.moon.phase();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<MoonPhaseResponse>(
      future: _moon,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final error = snapshot.error;
          return Text(error is FreeAstroException ? error.message : '$error');
        }
        if (!snapshot.hasData) return const CircularProgressIndicator();
        final phase = snapshot.data!.phase;
        return Text('${phase.name}: ${phase.illumination.round()}% lit');
      },
    );
  }
}
```

Create the future once (in `initState` or a `late final` field), not inside
`build`, so rebuilds do not send new requests. To cancel a request when a
screen goes away, pass `RequestOptions(abortTrigger: completer.future)` and
complete the completer in `dispose()`.

## Resources and methods

Every operation in the [OpenAPI document](spec/freeastro.json) (142 today) has
a method. Resources follow the API paths, with the same names as the
TypeScript and Python SDKs:

```dart
client.natal.calculate(...)                       // POST /api/v1/natal/calculate
client.western.natal.insights(...)                // POST /api/v1/western/natal/insights
client.western.progressions.secondaryExactAspects(...)
client.vedic.panchang(...)                        // POST /api/v2/vedic/panchang
client.chinese.calendar(date: '2026-02-17', lang: 'en') // GET /api/v1/chinese/calendar/{date}
client.horoscope.daily.sign(sign: 'aries')        // GET /api/v3/horoscope/daily/sign
```

Operations with a JSON body take the body as the first argument; path, query
and header parameters are named arguments; every method also takes
`options: RequestOptions(...)`.

When an operation exists in several API versions, the plain name calls the
latest version and older ones carry a suffix: `client.vedic.chart` calls
`/api/v2/vedic/chart`, `client.vedic.chartV1` calls `/api/v1/vedic/chart`.
Deprecated operations are annotated with `@Deprecated`.

Resource groups: `ai`, `chinese`, `ephemeris`, `geo`, `horoscope`, `moon`,
`natal`, `numerology`, `skyEvents`, `space`, `transits`, `vedic` and `western`
(with `astrocartography`, `directions`, `electional`, `natal`, `progressions`,
`returns`, `signs`, `transits` and more). `freeAstroOperations` lists every
operation with its method.

### Models

Request and response classes are generated from the spec's schemas. Each has
a `const` constructor, `fromJson`, `toJson` and `additionalProperties`, which
keeps fields the API added after this SDK version was built (and lets you send
fields the SDK does not know yet). String enums are extension types, so
`SkyEventsPreset.daily` autocompletes while unknown future values still decode.

Every JSON response is typed. Decoding is lenient, because some response
schemas were inferred from samples: a missing or `null` required field takes an
empty value of its type (`0`, `''`, `false`, an empty list or object) instead
of throwing, unknown fields land in `additionalProperties`, and enum-like
strings accept values the SDK does not know yet. Only a value of the wrong JSON
type (a string where the spec says object, say) throws
`FreeAstroDecodeException`, whose `body` holds the decoded JSON. Request models
keep their required constructor parameters.

The progression endpoints (`client.western.progressions.secondary` and the
other progression types) return either the chart model or
`ProgressionTableResponse`, depending on the requested mode, typed as `Object`:

```dart
final result = await client.western.progressions.secondary(request);
if (result is ProgressionTableResponse) print(result.tables);
```

Chart renders that can answer with several media types (the
`client.natal.chart*` and `client.natal.experimental` renders,
`client.vedic.visual.chart`, `client.vedic.kpRender`) return
`FreeAstroContent` with `bytes`, `contentType`, `text` and `isText`; with
Flutter, show SVG with `flutter_svg` (`SvgPicture.string(content.text)`) and
PNG with `Image.memory(content.bytes)`. `client.space.chartSvg` returns the
SVG as a `String`.
`client.natal.report` also returns `FreeAstroContent`: the job status as JSON
(`PsychologicalReportJobResponse.fromJson(content.json as Map<String, dynamic>)`)
or, with `format: 'pdf'`, the finished PDF in `bytes`.

### Other endpoints

```dart
final data = await client.request('POST', '/api/v1/some/new-endpoint',
    body: {'example': true});
final raw = await client.requestRaw('GET', '/api/v1/some/file');
```

## Retries, timeouts and cancellation

The same policy as every FreeAstroAPI SDK:

- **429** is retried for every operation (the API rejected the request before
  running it). The wait is the `Retry-After` header (seconds or an HTTP date)
  or `retry_after_ms` from the error body. If it is longer than 30 seconds the
  client does not wait: it throws `FreeAstroRateLimitException` with
  `retryAfter` set so you can schedule the retry.
- **408, 500, 502, 503, 504, network errors and timeouts** are retried for
  every operation except the side-effecting ones listed in
  `freeAstroSideEffectingOperations`: `v1_natal_calculate` (may create a paid
  report job), `v1_ai_generate`, `v2_vedic_chat`, `v2_western_chat`,
  `v2_vedic_qa`, `v1_western_transits_timeline` and
  `v1_western_transits_insights`. Those are retried only when the request
  carries an idempotency key (`RequestOptions(idempotencyKey: ...)` or the
  method's own `idempotencyKey` argument, sent as `Idempotency-Key`) or sets
  `RequestOptions(retry: true)`.
- Other 4xx responses are never retried.
- Backoff is exponential with full jitter: a random delay up to 0.5 s, 1 s,
  2 s... capped at 8 s. `maxRetries` (default 2) bounds the number of retries;
  `RequestOptions(maxRetries: ...)` overrides it per request and
  `RequestOptions(retry: false)` disables retries.
- `timeout` applies to each attempt; a timed-out or cancelled request is
  aborted, not left running.

```dart
await client.natal.calculate(request,
    options: const RequestOptions(
      idempotencyKey: 'chart-42', // makes 5xx/network retries safe
      timeout: Duration(seconds: 60),
      maxRetries: 4,
    ));
```

## Errors

Every failure is a `FreeAstroException`:

| Exception | When |
| --- | --- |
| `FreeAstroValidationException` | 400 or 422; `fieldErrors` lists field problems |
| `FreeAstroAuthenticationException` | 401: missing or invalid API key |
| `FreeAstroPermissionException` | 403: plan does not include the operation |
| `FreeAstroNotFoundException` | 404 |
| `FreeAstroConflictException` | 409 |
| `FreeAstroRateLimitException` | 429; `retryAfter` (from `Retry-After` or `retry_after_ms`) |
| `FreeAstroServerException` | 5xx |
| `FreeAstroApiException` | any other HTTP error (base of the above): `statusCode`, `message`, `code`, `body`, `errorResponse`, `requestId` |
| `FreeAstroTimeoutException` | no response within `timeout` |
| `FreeAstroConnectionException` | network failure (base of the timeout exception) |
| `FreeAstroAbortedException` | cancelled through `abortTrigger` |
| `FreeAstroDecodeException` | success response with a value of the wrong JSON type |

```dart
try {
  await client.geo.search(q: 'Paris');
} on FreeAstroRateLimitException catch (error) {
  print('Retry after ${error.retryAfter}');
} on FreeAstroApiException catch (error) {
  print('${error.statusCode} ${error.message} (request ${error.requestId})');
}
```

## Client identification

On native platforms the client sends `User-Agent: freeastroapi-dart/<version>`
and the same value in `x-freeastro-client`. Browsers do not allow scripts to
set `User-Agent`, and custom headers need a CORS preflight that the API has to
allow, so on the web both are off by default (`sendClientHeaders: false`).

The API's CORS policy allows `X-FreeAstro-Client` from the next backend
release. Once that release is live you can opt in on the web with
`FreeAstro(..., sendClientHeaders: true)` (browsers still drop
`User-Agent`); the web default stays `false` for now.

## Development

Dart does not need to be installed locally; the commands work the same in
`docker run --rm -v "$PWD":/work -w /work dart:3.13.6 ...`.

```sh
dart pub get
dart run tool/generate.dart          # regenerate lib/src/generated and test/generated
dart run tool/generate.dart --check  # fail if generated code is stale (CI)
dart format --set-exit-if-changed .
dart analyze --fatal-infos
dart test                            # unit, operation-coverage and generator tests
python3 scripts/with_prism.py -- dart test -t contract   # every method against a Prism mock (needs Node.js)
FREEASTRO_TEST_API_KEY=... dart test -t live              # read-only production smoke test
```

`spec/freeastro.json` is the production spec normalised by
`scripts/spec_sync.py` (shared, byte for byte, with the other FreeAstroAPI
SDKs). The `Sync spec` workflow refreshes it daily and opens a pull request
from `spec-sync/auto` when it changes.

## Releasing

Bump `version` in `pubspec.yaml` and `packageVersion` in
`lib/src/version.dart`, update `CHANGELOG.md`, then push a matching tag
(`git tag v0.1.1 && git push origin v0.1.1`). The `Release` workflow runs the
checks and publishes to pub.dev through GitHub Actions OIDC.

Licensed under the Apache License 2.0.
