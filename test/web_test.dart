// Platform-independent checks, run in the browser by CI
// (`dart test -p chrome test/web_test.dart`) and on the VM by `dart test`.
import 'dart:convert';

import 'package:freeastroapi/freeastroapi.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const bool isWeb = bool.fromEnvironment('dart.library.js_interop');

void main() {
  test('calls the API and decodes a typed response', () async {
    final requests = <http.Request>[];
    final client = FreeAstro(
      apiKey: 'test_key',
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
            jsonEncode({
              'results': [
                {
                  'name': 'Paris',
                  'country': 'FR',
                  'lat': 48.85,
                  'lng': 2.35,
                  'timezone': 'Europe/Paris',
                  'population': 2100000,
                },
              ],
              'count': 1,
            }),
            200,
            headers: {'content-type': 'application/json'});
      }),
    );
    final cities = await client.geo.search(q: 'Paris');
    expect(cities.results.single.population, 2100000);
    final headers = requests.single.headers;
    expect(headers['x-api-key'], 'test_key');
    // Browsers forbid User-Agent and the API's CORS policy must allow custom
    // headers, so identification headers are only sent off the web.
    expect(headers.containsKey('user-agent'), !isWeb);
    expect(headers.containsKey('x-freeastro-client'), !isWeb);
  });

  test('maps errors', () async {
    final client = FreeAstro(
      apiKey: 'test_key',
      maxRetries: 0,
      httpClient: MockClient((_) async => http.Response(
          jsonEncode({'detail': 'Invalid API key'}), 401,
          headers: {'content-type': 'application/json'})),
    );
    await expectLater(client.geo.search(q: 'Paris'),
        throwsA(isA<FreeAstroAuthenticationException>()));
  });
}
