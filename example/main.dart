// Run with: FREEASTRO_API_KEY=... dart run example/main.dart
//
// This is a server-side / command-line example. In a Flutter app, do not
// embed the API key: call your own backend (or a proxy that adds the key)
// and pass its URL as `baseUrl`.
import 'dart:io';

import 'package:freeastroapi/freeastroapi.dart';

Future<void> main() async {
  final apiKey = Platform.environment['FREEASTRO_API_KEY'];
  if (apiKey == null || apiKey.isEmpty) {
    stderr.writeln('Set FREEASTRO_API_KEY first.');
    exitCode = 64;
    return;
  }

  final client = FreeAstro(apiKey: apiKey);
  try {
    // Geo search: resolve a birthplace to coordinates and a timezone.
    final cities = await client.geo.search(q: 'Paris', limit: 1);
    final paris = cities.results.first;
    print('${paris.name}, ${paris.country}: ${paris.lat}, ${paris.lng} '
        '(${paris.timezone})');

    // Western sun sign (typed response).
    final sun = await client.western.signs.sun(
      const NatalChartRequest(year: 1990, month: 6, day: 15, city: 'Paris'),
    );
    print('Sun in ${sun.sign} at ${sun.degree.toStringAsFixed(2)} degrees');

    // Natal chart. This response is not described by the OpenAPI document
    // yet, so it is returned as decoded JSON.
    final chart = await client.natal.calculate(
      const NatalChartRequest(
        year: 1990,
        month: 6,
        day: 15,
        hour: 14,
        minute: 30,
        city: 'Paris',
      ),
    ) as Map<String, dynamic>;
    print('Natal chart sections: ${chart.keys.join(', ')}');

    // Vedic panchang (typed response).
    final panchang = await client.vedic.panchang(
      const PanchangRequestV2(
        year: 2026,
        month: 1,
        day: 14,
        hour: 6,
        minute: 0,
        city: 'Delhi',
      ),
    );
    print('Delhi sunrise ${panchang.sunrise}, sunset ${panchang.sunset}');

    // Moon phase (GET with query parameters).
    final moon = await client.moon.phase(date: '2026-01-15');
    print('Moon: ${moon.phase.name}, '
        '${(moon.phase.illumination).toStringAsFixed(0)}% illuminated');
  } on FreeAstroRateLimitException catch (error) {
    stderr.writeln('Rate limited; retry after ${error.retryAfter}');
  } on FreeAstroApiException catch (error) {
    stderr.writeln('API error ${error.statusCode}: ${error.message} '
        '(request id ${error.requestId})');
  } on FreeAstroException catch (error) {
    stderr.writeln('Request failed: $error');
  } finally {
    client.close();
  }
}
