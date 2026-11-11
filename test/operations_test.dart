// Every operation in spec/freeastro.json has exactly one client method, and
// each method sends the documented request and decodes a schema-valid
// response (fixtures in test/generated/operation_calls.dart).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:freeastroapi/freeastroapi.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'generated/operation_calls.dart';

void main() {
  final spec = jsonDecode(File('spec/freeastro.json').readAsStringSync())
      as Map<String, dynamic>;
  final specOperations = <String, String>{
    for (final path in (spec['paths'] as Map<String, dynamic>).entries)
      for (final op in (path.value as Map<String, dynamic>).entries)
        if (op.value is Map && (op.value as Map)['operationId'] is String)
          (op.value as Map)['operationId'] as String:
              '${op.key.toUpperCase()} ${path.key}',
  };

  test('every spec operation maps to exactly one method', () {
    expect(specOperations, isNotEmpty);
    expect(freeAstroOperations.map((o) => o.operationId).toSet(),
        specOperations.keys.toSet());
    expect(freeAstroOperations, hasLength(specOperations.length));
    final accessors = freeAstroOperations.map((o) => o.accessor.join('.'));
    expect(accessors.toSet(), hasLength(accessors.length));
    for (final op in freeAstroOperations) {
      expect('${op.method} ${op.path}', specOperations[op.operationId]);
    }
    expect(operationCalls.keys.toSet(), specOperations.keys.toSet());
    expect(contractCalls.keys.toSet(), specOperations.keys.toSet());
  });

  for (final op in freeAstroOperations) {
    test('${op.accessor.join('.')} calls ${op.method} ${op.path}', () async {
      final fixture = operationCalls[op.operationId]!;
      final requests = <http.Request>[];
      final client = FreeAstro(
        apiKey: 'test_key',
        maxRetries: 0,
        httpClient: MockClient((request) async {
          requests.add(request);
          final response = fixture.response;
          final bytes = response is List<dynamic> && fixture.kind != 'json'
              ? Uint8List.fromList(response.cast<int>())
              : utf8
                  .encode(response is String ? response : jsonEncode(response));
          return http.Response.bytes(bytes, 200,
              headers: {'content-type': fixture.contentType});
        }),
      );

      final result = await fixture.call(client);

      final request = requests.single;
      expect(request.method, fixture.method);
      expect(request.url.path, fixture.path);
      expect(request.url.queryParameters.keys, containsAll(fixture.query));
      expect(request.headers['x-api-key'], 'test_key');
      if (fixture.body == null) {
        expect(request.body, isEmpty);
      } else {
        expect(jsonDecode(request.body), fixture.body);
      }
      switch (fixture.kind) {
        case 'json':
          if (result is FreeAstroModel) {
            expect(jsonDecode(jsonEncode(result)), fixture.response);
          }
        case 'text':
          expect(result, isA<String>());
        case 'bytes':
          expect(result, isA<Uint8List>());
        case 'content':
          expect(result, isA<FreeAstroContent>());
      }
    });
  }
}
