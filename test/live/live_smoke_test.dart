// Daily smoke test against production (.github/workflows/live-smoke.yml).
// Five cheap, read-only calls; retries are off so a failure never spends
// extra quota.
//
//   FREEASTRO_TEST_API_KEY=... dart test -t live
@Tags(['live'])
@TestOn('vm')
library;

import 'dart:io';

import 'package:freeastroapi/freeastroapi.dart';
import 'package:test/test.dart';

void main() {
  final apiKey = Platform.environment['FREEASTRO_TEST_API_KEY'] ?? '';
  final baseUrl =
      Platform.environment['FREEASTRO_BASE_URL'] ?? freeAstroDefaultBaseUrl;
  final skip = apiKey.isEmpty
      ? 'set FREEASTRO_TEST_API_KEY to call the production API'
      : null;

  late FreeAstro client;
  setUpAll(() {
    if (skip != null) return;
    client = FreeAstro(
        apiKey: apiKey,
        baseUrl: baseUrl,
        maxRetries: 0,
        timeout: const Duration(seconds: 60));
  });
  tearDownAll(() {
    if (skip == null) client.close();
  });

  test('geo search', skip: skip, () async {
    final cities = await client.geo.search(q: 'Paris', limit: 1);
    expect(cities.results, isNotEmpty);
    expect(cities.results.first.timezone, isNotEmpty);
  });

  test('moon phase', skip: skip, () async {
    final moon = await client.moon.phase(date: '2026-01-15');
    expect(moon.phase.name, isNotEmpty);
  });

  test('western sun sign', skip: skip, () async {
    final sign = await client.western.signs.sun(
        const NatalChartRequest(year: 1990, month: 6, day: 15, city: 'Paris'));
    expect(sign.signId, 'gemini');
  });

  test('natal chart', skip: skip, () async {
    final chart = await client.natal.calculate(const NatalChartRequest(
        year: 1990, month: 6, day: 15, hour: 14, minute: 30, city: 'Paris'));
    expect(chart, isA<Map<String, dynamic>>());
    expect(chart as Map, isNotEmpty);
  });

  test('vedic panchang', skip: skip, () async {
    final panchang = await client.vedic.panchang(const PanchangRequestV2(
        year: 2026, month: 1, day: 14, hour: 6, minute: 0, city: 'Delhi'));
    expect(panchang.sunrise, isNotEmpty);
  });
}
