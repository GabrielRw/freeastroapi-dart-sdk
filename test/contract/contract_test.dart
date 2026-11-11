// Contract tests: every SDK method against a Stoplight Prism mock of
// spec/freeastro.json.
//
// Prism validates each request (path, query, headers, JSON body) against the
// spec and reports mismatches in an `sl-violations` header, so a passing run
// means the SDK builds requests the API accepts. Each response must then
// decode into the method's return type.
//
//   python3 scripts/with_prism.py -- dart test -t contract
//   PRISM_URL=http://127.0.0.1:4010 dart test -t contract
//
// Request values are the minimal valid requests printed by
// `python3 scripts/spec_sync.py samples spec/freeastro.json` (or read from the
// file named by FREEASTRO_SAMPLES).
@Tags(['contract'])
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:freeastroapi/freeastroapi.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import '../generated/operation_calls.dart';

/// Records the headers of every response.
final class _Recording extends http.BaseClient {
  final http.Client _inner = http.Client();
  final List<Map<String, String>> responses = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _inner.send(request);
    responses.add(response.headers);
    return response;
  }

  @override
  void close() => _inner.close();
}

Map<String, dynamic> _loadSamples() {
  final file = Platform.environment['FREEASTRO_SAMPLES'];
  final String text;
  if (file != null && file.isNotEmpty) {
    text = File(file).readAsStringSync();
  } else {
    final result = Process.runSync(
        'python3', ['scripts/spec_sync.py', 'samples', 'spec/freeastro.json']);
    if (result.exitCode != 0) throw StateError('${result.stderr}');
    text = result.stdout as String;
  }
  return jsonDecode(text) as Map<String, dynamic>;
}

List<Map<String, dynamic>> _violations(Map<String, String> headers) {
  final raw = headers['sl-violations'];
  if (raw == null || raw.isEmpty) return const [];
  return (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
}

bool _inRequest(Map<String, dynamic> v) =>
    (v['location'] as List<dynamic>).first == 'request';

void main() {
  final prismUrl = Platform.environment['PRISM_URL'] ?? '';
  if (prismUrl.isEmpty) {
    test('contract tests', () {},
        skip:
            'set PRISM_URL (or run scripts/with_prism.py) for contract tests');
    return;
  }

  final samples = _loadSamples();
  final recording = _Recording();
  final client = FreeAstro(
      apiKey: 'contract-test-key',
      baseUrl: prismUrl,
      maxRetries: 0,
      timeout: const Duration(seconds: 60),
      httpClient: recording);
  var decoded = 0;
  final prismBodies = <String>[];
  final schemaless = <String>[];
  tearDownAll(() {
    recording.close();
    // ignore: avoid_print
    print('Contract: $decoded responses decoded; '
        '${schemaless.length} schemaless renders Prism cannot serialise '
        '(${schemaless.join(', ')}); ${prismBodies.length} mock bodies that '
        'break their own schema (${prismBodies.join(', ')}).');
  });

  test('every operation has a sample', () {
    expect(samples.keys.toSet(),
        freeAstroOperations.map((o) => o.operationId).toSet());
  });

  for (final op in freeAstroOperations) {
    test(op.accessor.join('.'), () async {
      recording.responses.clear();
      final sample = samples[op.operationId] as Map<String, dynamic>;
      try {
        await contractCalls[op.operationId]!(client, sample);
      } on FreeAstroServerException catch (error) {
        // Prism validates the request, then cannot serialise schemaless image
        // bodies (image/svg+xml, image/png) and answers 500.
        if (error.statusCode == 500 &&
            jsonEncode(error.body).contains('Cannot find serializer')) {
          schemaless.add(op.operationId);
          return;
        }
        fail('${op.method} ${op.path} failed: $error\nbody: ${error.body}');
      } on FreeAstroApiException catch (error) {
        final headers = recording.responses.isEmpty
            ? const <String, String>{}
            : recording.responses.last;
        fail('${op.method} ${op.path} failed: $error\n'
            'violations: ${headers['sl-violations']}\nbody: ${error.body}');
      } on FreeAstroDecodeException catch (error) {
        // Prism also reports where its own mock body breaks the response
        // schema (recursive schemas are cut short); that is not the SDK's
        // fault, anything else is.
        final violations = _violations(recording.responses.last);
        if (violations.any((v) => !_inRequest(v))) {
          prismBodies.add(op.operationId);
          return;
        }
        fail('${op.method} ${op.path}: $error');
      }
      decoded++;
      final violations = _violations(recording.responses.last);
      expect(violations.where(_inRequest), isEmpty,
          reason: 'request violations for ${op.method} ${op.path}');
    });
  }
}
