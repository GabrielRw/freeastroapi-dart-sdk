import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:freeastroapi/freeastroapi.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

http.Response json(Object? body,
        {int status = 200, Map<String, String> headers = const {}}) =>
    http.Response(jsonEncode(body), status,
        headers: {'content-type': 'application/json', ...headers});

/// A client whose requests are recorded and answered by [handler].
({FreeAstro client, List<http.Request> requests}) mock(
  FutureOr<http.Response> Function(http.Request request, int attempt) handler, {
  int maxRetries = 2,
  Duration timeout = const Duration(seconds: 5),
  bool? sendClientHeaders,
}) {
  final requests = <http.Request>[];
  final httpClient = MockClient((request) async {
    requests.add(request);
    return handler(request, requests.length);
  });
  final client = sendClientHeaders == null
      ? FreeAstro(
          apiKey: 'test_key',
          httpClient: httpClient,
          maxRetries: maxRetries,
          timeout: timeout)
      : FreeAstro(
          apiKey: 'test_key',
          httpClient: httpClient,
          maxRetries: maxRetries,
          timeout: timeout,
          sendClientHeaders: sendClientHeaders);
  return (client: client, requests: requests);
}

const city = {
  'name': 'Paris',
  'country': 'FR',
  'lat': 48.85,
  'lng': 2.35,
  'timezone': 'Europe/Paris',
  'population': 2100000,
};

void main() {
  group('configuration', () {
    test('rejects an empty API key', () {
      expect(() => FreeAstro(apiKey: '  '), throwsArgumentError);
    });

    test('rejects a relative base URL', () {
      expect(
          () => FreeAstro(apiKey: 'k', baseUrl: '/api'), throwsArgumentError);
    });

    test('strips a trailing slash from the base URL', () async {
      final requests = <http.Request>[];
      final client = FreeAstro(
        apiKey: 'k',
        baseUrl: 'https://proxy.example.com/astro/',
        httpClient: MockClient((request) async {
          requests.add(request);
          return json({'results': <Object?>[], 'count': 0});
        }),
      );
      await client.geo.search(q: 'Paris');
      expect(requests.single.url.toString(),
          'https://proxy.example.com/astro/api/v2/geo/search?q=Paris');
    });

    test('package version matches pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final version =
          RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec)!;
      expect(FreeAstro.sdkVersion, version.group(1));
      expect(FreeAstro.clientName, 'freeastroapi-dart/${version.group(1)}');
    });
  });

  group('headers', () {
    test('sends the API key, accept and client identification', () async {
      final m = mock((_, __) => json({'results': <Object?>[], 'count': 0}));
      await m.client.geo.search(q: 'Paris');
      final headers = m.requests.single.headers;
      expect(headers['x-api-key'], 'test_key');
      expect(headers['accept'], 'application/json');
      expect(headers['user-agent'], FreeAstro.clientName);
      expect(headers['x-freeastro-client'], FreeAstro.clientName);
      expect(headers.containsKey('content-type'), isFalse);
    });

    test('can omit identification headers (the web default)', () async {
      final m = mock((_, __) => json({'results': <Object?>[], 'count': 0}),
          sendClientHeaders: false);
      await m.client.geo.search(q: 'Paris');
      final headers = m.requests.single.headers;
      expect(headers.containsKey('user-agent'), isFalse);
      expect(headers.containsKey('x-freeastro-client'), isFalse);
      expect(headers['x-api-key'], 'test_key');
    });

    test('per-request headers cannot replace the API key', () async {
      final m = mock((_, __) => json({'results': <Object?>[], 'count': 0}));
      await m.client.geo.search(
          q: 'Paris',
          options: const RequestOptions(
              headers: {'X-Api-Key': 'other', 'Accept-Language': 'fr'},
              idempotencyKey: 'abc'));
      final headers = m.requests.single.headers;
      expect(headers['x-api-key'], 'test_key');
      expect(headers['accept-language'], 'fr');
      expect(headers['idempotency-key'], 'abc');
    });
  });

  group('requests', () {
    test('query call: encodes parameters and skips nulls', () async {
      final m = mock((_, __) => json({
            'results': [city],
            'count': 1,
          }));
      final result =
          await m.client.geo.search(q: 'Saint-Étienne, FR', limit: 3);
      final url = m.requests.single.url;
      expect(m.requests.single.method, 'GET');
      expect(url.path, '/api/v2/geo/search');
      expect(url.queryParameters, {'q': 'Saint-Étienne, FR', 'limit': '3'});
      expect(result.count, 1);
      expect(result.results.single.timezone, 'Europe/Paris');
      expect(result.results.single.lat, 48.85);
    });

    test('body call: sends the model as JSON', () async {
      final m = mock((_, __) => json({'planets': <Object?>[]}));
      final chart = await m.client.natal.calculate(const NatalChartRequest(
        year: 1990,
        month: 6,
        day: 15,
        hour: 14,
        minute: 30,
        city: 'Paris',
        additionalProperties: {'experimental_flag': true},
      ));
      final request = m.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/natal/calculate');
      expect(request.headers['content-type'], startsWith('application/json'));
      expect(jsonDecode(request.body), {
        'experimental_flag': true,
        'year': 1990,
        'month': 6,
        'day': 15,
        'hour': 14,
        'minute': 30,
        'city': 'Paris',
      });
      // The natal chart response is not described by the spec yet: raw JSON.
      expect((chart as Map)['planets'], isEmpty);
    });

    test('path parameters are percent-encoded', () async {
      final m = mock((_, __) => json({'status': 'done'}));
      await m.client.natal.report(jobId: 'a b/c', format: 'json');
      expect(m.requests.single.url.toString(),
          'https://api.freeastroapi.com/api/v1/natal/report/a%20b%2Fc?format=json');
    });

    test('the latest API version gets the plain name', () async {
      final m = mock((_, __) => json(<String, Object?>{}));
      await m.client.vedic.panchangV1(PanchangRequestV1.fromJson(const {
        'year': 2026,
        'month': 1,
        'day': 14,
        'hour': 6,
        'minute': 0,
        'city': 'Delhi',
      }));
      await m.client.horoscope.daily.signV1(sign: 'aries');
      await m.client.horoscope.daily.signV2(sign: 'aries');
      expect(m.requests.map((r) => r.url.path), [
        '/api/v1/vedic/panchang',
        '/api/v1/horoscope/daily/sign',
        '/api/v2/horoscope/daily/sign',
      ]);
    });

    test('request() reaches any endpoint and encodes models', () async {
      final m = mock((_, __) => json({'ok': true}));
      final result =
          await m.client.request('POST', '/api/v9/new-thing', query: {
        'tags': ['a', 'b'],
        'flag': false,
      }, body: {
        'nested': const NatalChartRequest(year: 2000, month: 1, day: 1),
      });
      expect(result, {'ok': true});
      final request = m.requests.single;
      expect(request.url.query, 'tags=a&tags=b&flag=false');
      expect(jsonDecode(request.body), {
        'nested': {'year': 2000, 'month': 1, 'day': 1},
      });
    });
  });

  group('responses', () {
    test('SVG/PNG renders return the body with its content type', () async {
      const svg = '<svg xmlns="http://www.w3.org/2000/svg"></svg>';
      final m = mock((request, _) {
        expect(request.headers['accept'], 'image/png, image/svg+xml');
        return http.Response(svg, 200,
            headers: {'content-type': 'image/svg+xml; charset=utf-8'});
      });
      final content = await m.client.vedic.visual
          .chart(VedicVisualChartRequest.fromJson(const {
        'year': 1990,
        'month': 6,
        'day': 15,
        'hour': 14,
        'minute': 30,
        'city': 'Delhi',
        'divisions': [1, 9],
      }));
      expect(content.mediaType, 'image/svg+xml');
      expect(content.isText, isTrue);
      expect(content.text, svg);
    });

    test('binary bodies are returned byte for byte', () async {
      final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 0, 255]);
      final m = mock((_, __) => http.Response.bytes(png, 200,
          headers: {'content-type': 'image/png'}));
      final content = await m.client.requestRaw('GET', '/chart.png');
      expect(content.bytes, png);
      expect(content.isText, isFalse);
      expect(await m.client.request('GET', '/chart.png'), png);
    });

    test('unknown fields are kept and round-trip', () async {
      final m = mock((_, __) => json({
            'results': [
              {...city, 'admin_code': '75'},
            ],
            'count': 1,
            'next_cursor': 'abc',
          }));
      final result = await m.client.geo.search(q: 'Paris');
      expect(result.additionalProperties, {'next_cursor': 'abc'});
      expect(result.results.single.additionalProperties, {'admin_code': '75'});
      expect(result.toJson()['next_cursor'], 'abc');
      expect(result.results.single.toJson()['admin_code'], '75');
    });

    test('a response that breaks the schema throws FreeAstroDecodeException',
        () async {
      final m = mock((_, __) => json({'results': 'oops', 'count': 1},
          headers: {'x-request-id': 'req-1'}));
      final error = await m.client.geo
          .search(q: 'Paris')
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(error, isA<FreeAstroDecodeException>());
      error as FreeAstroDecodeException;
      expect(error.body, {'results': 'oops', 'count': 1});
      expect(error.requestId, 'req-1');
    });

    test('extension-type enums accept unknown values', () {
      expect(SkyEventsPreset.values, contains(SkyEventsPreset.daily));
      const future = SkyEventsPreset('weekly');
      expect(future, 'weekly');
      expect(jsonEncode({'preset': SkyEventsPreset.full}), '{"preset":"full"}');
    });

    test('discriminated unions decode to the matching model', () {
      final request = NumerologyProfileRequest.fromJson(const {
        'subject': {'birth_date': '1815-12-10'},
        'method': {'system': 'chaldean'},
      });
      expect(request.method, isA<ChaldeanMethodRequest>());
      expect(request.subject.birthDate, '1815-12-10');
      final unknown = NumerologyProfileRequest.fromJson(const {
        'subject': {'birth_date': '1815-12-10'},
        'method': {'system': 'mayan'},
      });
      expect(unknown.method, {'system': 'mayan'});
    });
  });

  group('errors', () {
    Future<Object?> failure(int status, Object? body,
        {Map<String, String> headers = const {}}) async {
      final m = mock((_, __) => json(body, status: status, headers: headers),
          maxRetries: 0);
      return m.client.geo
          .search(q: 'Paris')
          .then<Object?>((_) => null, onError: (Object e) => e);
    }

    test('401 -> FreeAstroAuthenticationException', () async {
      final error = await failure(401, {'detail': 'Invalid API key'},
          headers: {'x-request-id': 'req-401'});
      expect(error, isA<FreeAstroAuthenticationException>());
      error as FreeAstroApiException;
      expect(error.statusCode, 401);
      expect(error.message, 'Invalid API key');
      expect(error.requestId, 'req-401');
      expect(error.body, {'detail': 'Invalid API key'});
    });

    test('403 / 404 / 409 / 5xx map to their classes', () async {
      expect(await failure(403, {'detail': 'x'}),
          isA<FreeAstroPermissionException>());
      expect(await failure(404, {'detail': 'x'}),
          isA<FreeAstroNotFoundException>());
      expect(await failure(409, {'detail': 'x'}),
          isA<FreeAstroConflictException>());
      expect(
          await failure(502, {'detail': 'x'}), isA<FreeAstroServerException>());
    });

    test('422 -> FreeAstroValidationException with field errors', () async {
      final error = await failure(422, {
        'detail': [
          {
            'loc': ['query', 'q'],
            'msg': 'Field required',
            'type': 'missing',
          },
        ],
      });
      expect(error, isA<FreeAstroValidationException>());
      error as FreeAstroValidationException;
      expect(error.message, 'query.q: Field required');
      expect(error.fieldErrors.single.location, 'query.q');
    });

    test('ErrorResponse bodies provide code and trace id', () async {
      final error = await failure(400, {
        'detail': 'Unknown city',
        'code': 'city_not_found',
        'trace_id': 't1'
      });
      expect(error, isA<FreeAstroValidationException>());
      error as FreeAstroApiException;
      expect(error.code, 'city_not_found');
      expect(error.requestId, 't1');
    });

    test('429 -> FreeAstroRateLimitException with retryAfter', () async {
      final error = await failure(429, {'detail': 'Slow down'},
          headers: {'retry-after': '7'});
      expect(error, isA<FreeAstroRateLimitException>());
      expect((error as FreeAstroRateLimitException).retryAfter,
          const Duration(seconds: 7));
    });

    test('other statuses -> FreeAstroApiException; text bodies kept', () async {
      final m = mock((_, __) => http.Response('Payment required', 402),
          maxRetries: 0);
      final error = await m.client.geo
          .search(q: 'Paris')
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(error.runtimeType, FreeAstroApiException);
      error as FreeAstroApiException;
      expect(error.body, 'Payment required');
      expect(error.message, 'Payment required');
    });

    test('network failures -> FreeAstroConnectionException', () async {
      final m =
          mock((_, __) => throw http.ClientException('offline'), maxRetries: 0);
      await expectLater(m.client.geo.search(q: 'Paris'),
          throwsA(isA<FreeAstroConnectionException>()));
    });
  });

  group('retries', () {
    test('429 is retried, honouring Retry-After', () async {
      final m = mock((_, attempt) => attempt == 1
          ? json({'detail': 'busy'}, status: 429, headers: {'retry-after': '0'})
          : json({'results': <Object?>[], 'count': 0}));
      final result = await m.client.geo.search(q: 'Paris');
      expect(result.count, 0);
      expect(m.requests, hasLength(2));
    });

    test('POST is retried on 429 (the request was not processed)', () async {
      final m = mock((_, attempt) => attempt == 1
          ? json({'detail': 'busy'}, status: 429, headers: {'retry-after': '0'})
          : json({'ok': true}));
      await m.client.natal
          .calculate(const NatalChartRequest(year: 1990, month: 6, day: 15));
      expect(m.requests, hasLength(2));
    });

    test('GET is retried on 5xx with backoff, up to maxRetries', () async {
      final m =
          mock((_, __) => json({'detail': 'down'}, status: 503), maxRetries: 2);
      final stopwatch = Stopwatch()..start();
      await expectLater(m.client.geo.search(q: 'Paris'),
          throwsA(isA<FreeAstroServerException>()));
      expect(m.requests, hasLength(3));
      // 0.25-0.5 s then 0.5-1 s of jittered backoff.
      expect(stopwatch.elapsedMilliseconds, greaterThanOrEqualTo(700));
    });

    test('POST is not retried on 5xx unless replay-safe', () async {
      final m = mock((_, __) => json({'detail': 'down'}, status: 500));
      const body = NatalChartRequest(year: 1990, month: 6, day: 15);
      await expectLater(m.client.natal.calculate(body),
          throwsA(isA<FreeAstroServerException>()));
      expect(m.requests, hasLength(1));

      final retried = mock((_, attempt) => attempt == 1
          ? json({'detail': 'down'}, status: 500)
          : json({'ok': true}));
      await retried.client.natal.calculate(body,
          options: const RequestOptions(idempotencyKey: 'natal-1'));
      expect(retried.requests, hasLength(2));
      expect(retried.requests.last.headers['idempotency-key'], 'natal-1');
    });

    test('retry: false and maxRetries: 0 disable retries', () async {
      final m = mock((_, __) =>
          json({'detail': 'busy'}, status: 429, headers: {'retry-after': '0'}));
      await expectLater(
          m.client.geo
              .search(q: 'Paris', options: const RequestOptions(retry: false)),
          throwsA(isA<FreeAstroRateLimitException>()));
      expect(m.requests, hasLength(1));
    });

    test('a Retry-After beyond 30 s is not waited for', () async {
      final m = mock((_, __) => json({'detail': 'quota'},
          status: 429, headers: {'retry-after': '3600'}));
      await expectLater(m.client.geo.search(q: 'Paris'),
          throwsA(isA<FreeAstroRateLimitException>()));
      expect(m.requests, hasLength(1));
    });

    test('network failures of GET requests are retried', () async {
      final m = mock((_, attempt) => attempt == 1
          ? throw http.ClientException('reset')
          : json({'results': <Object?>[], 'count': 0}));
      await m.client.geo.search(q: 'Paris');
      expect(m.requests, hasLength(2));
    });
  });

  group('timeouts and cancellation', () {
    test('a slow response throws FreeAstroTimeoutException', () async {
      final m = mock((_, __) async {
        await Future<void>.delayed(const Duration(seconds: 2));
        return json({'results': <Object?>[], 'count': 0});
      }, maxRetries: 0, timeout: const Duration(milliseconds: 50));
      await expectLater(m.client.geo.search(q: 'Paris'),
          throwsA(isA<FreeAstroTimeoutException>()));
    });

    test('abortTrigger cancels the request', () async {
      final m = mock((_, __) async {
        await Future<void>.delayed(const Duration(seconds: 2));
        return json({'results': <Object?>[], 'count': 0});
      });
      final cancel = Completer<void>();
      final future = m.client.geo.search(
          q: 'Paris', options: RequestOptions(abortTrigger: cancel.future));
      Timer(const Duration(milliseconds: 20), cancel.complete);
      await expectLater(future, throwsA(isA<FreeAstroAbortedException>()));
    });
  });
}
