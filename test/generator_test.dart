// Generator tests on test/fixtures/synthetic-spec.json (shared with the other
// FreeAstroAPI SDKs). It covers what the production spec does not have yet:
// component names that are not identifiers or clash with dart:core, an
// ErrorResponse schema on 4xx/5xx, 201 and `+json` responses, and non-JSON
// bodies (SVG, PNG, Markdown, PDF, mixed). The output is compiled, analysed
// and exercised in a scratch package.
@TestOn('vm')
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../tool/src/generator.dart';

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/synthetic-spec.json').readAsStringSync())
          as Map<String, dynamic>;
  const layout = GeneratorLayout(testFile: 'test/operation_calls.dart');
  final output = generate(fixture, layout: layout);
  final models = output.files['lib/src/generated/models.dart']!;
  final resources = output.files['lib/src/generated/resources.dart']!;

  test('sanitises component names', () {
    expect(models, contains('final class ThingInput implements'));
    expect(models, contains('final class ThingOutput implements'));
    // `Record` is a dart:core type.
    expect(models, contains('final class RecordModel implements'));
    expect(models, contains('final class ErrorResponse implements'));
  });

  test('maps response media types to Dart types', () {
    final compact = resources.replaceAll(RegExp(r'\s+'), ' ');
    expect(compact, contains('Future<String> svg(RenderRequest body,'));
    expect(compact, contains('Future<Uint8List> png('));
    expect(compact,
        contains('Future<FreeAstroContent> mixed(RenderRequest body,'));
    expect(compact, contains('Future<String> markdown('));
    expect(compact, contains('Future<Uint8List> pdf({required String jobId,'));
    // 201 response and an `application/vnd.freeastro+json` body.
    expect(compact, contains('Future<RecordModel> item('));
    expect(compact, contains('Future<ThingOutput> create(ThingInput body,'));
    expect(compact, contains("accept: 'application/vnd.freeastro+json'"));
    expect(compact, contains('createV1('));
  });

  test('rejects request bodies it cannot encode', () {
    final broken = jsonDecode(jsonEncode(fixture)) as Map<String, dynamic>;
    final post = ((broken['paths'] as Map)['/api/v1/things/create']
        as Map)['post'] as Map;
    post['requestBody'] = {
      'content': {
        'multipart/form-data': {'schema': <String, dynamic>{}},
      },
    };
    expect(() => generate(broken), throwsStateError);
  });

  test('generated code analyses cleanly and works end to end', () async {
    final root = Directory.systemTemp.createTempSync('freeastro_synthetic_');
    addTearDown(() => root.deleteSync(recursive: true));

    void write(String path, String content) => File('${root.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    for (final file in Directory('lib/src').listSync().whereType<File>()) {
      write('lib/src/${file.uri.pathSegments.last}', file.readAsStringSync());
    }
    write('lib/freeastroapi.dart',
        File('lib/freeastroapi.dart').readAsStringSync());
    output.files.forEach(write);
    write('analysis_options.yaml',
        File('analysis_options.yaml').readAsStringSync());
    write('pubspec.yaml', File('pubspec.yaml').readAsStringSync());
    write('pubspec.lock', File('pubspec.lock').readAsStringSync());
    // The root package entry ("rootUri": "../") now points at the copy.
    write('.dart_tool/package_config.json',
        File('.dart_tool/package_config.json').readAsStringSync());
    write('bin/driver.dart', _driver);

    final analyze = await Process.run(
        Platform.resolvedExecutable, ['analyze', '--fatal-infos', '.'],
        workingDirectory: root.path);
    expect(analyze.exitCode, 0, reason: '${analyze.stdout}\n${analyze.stderr}');

    final run = await Process.run(Platform.resolvedExecutable,
        ['--packages=.dart_tool/package_config.json', 'bin/driver.dart'],
        workingDirectory: root.path);
    expect(run.exitCode, 0, reason: '${run.stdout}\n${run.stderr}');
    expect(run.stdout, contains('synthetic OK (8 operations)'));
  });
}

const _driver = r'''
import 'dart:convert';
import 'dart:typed_data';

import 'package:freeastroapi/freeastroapi.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../test/operation_calls.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

FreeAstro clientFor(http.Response Function(http.Request request) handler) =>
    FreeAstro(
        apiKey: 'k',
        maxRetries: 0,
        httpClient: MockClient((request) async => handler(request)));

Future<void> main() async {
  for (final entry in operationCalls.entries) {
    final fixture = entry.value;
    http.Request? seen;
    final client = clientFor((request) {
      seen = request;
      final response = fixture.response;
      final bytes = response is List<dynamic> && fixture.kind != 'json'
          ? Uint8List.fromList(response.cast<int>())
          : utf8.encode(response is String ? response : jsonEncode(response));
      return http.Response.bytes(bytes, 200,
          headers: {'content-type': fixture.contentType});
    });
    final result = await fixture.call(client);
    final request = seen!;
    check(request.method == fixture.method, '${entry.key}: method');
    check(request.url.path == fixture.path,
        '${entry.key}: path ${request.url.path} != ${fixture.path}');
    if (fixture.body != null) {
      check(jsonEncode(jsonDecode(request.body)) == jsonEncode(fixture.body),
          '${entry.key}: body ${request.body}');
    }
    final ok = switch (fixture.kind) {
      'text' => result is String,
      'bytes' => result is Uint8List,
      'content' => result is FreeAstroContent,
      _ => true,
    };
    check(ok, '${entry.key}: ${result.runtimeType} for ${fixture.kind}');
  }

  final markdown = await clientFor((request) {
    check(request.headers['accept'] == 'text/markdown', 'markdown accept');
    return http.Response('# Title', 200,
        headers: {'content-type': 'text/markdown; charset=utf-8'});
  }).docs.markdown();
  check(markdown == '# Title', 'markdown body');

  final pdf = await clientFor((request) => http.Response.bytes(
      [37, 80, 68, 70], 200,
      headers: {'content-type': 'application/pdf'})).docs.pdf(jobId: 'j 1');
  check(pdf.length == 4 && pdf.first == 37, 'pdf bytes');

  final mixed = await clientFor((request) => http.Response(
          '<svg/>', 200, headers: {'content-type': 'image/svg+xml'}))
      .render
      .mixed(const RenderRequest(size: 500));
  check(mixed.isText && mixed.text == '<svg/>', 'mixed svg');

  final thing = await clientFor((request) => http.Response(
          jsonEncode({'id': 't1', 'name': 'n', 'owner': {'thing_id': 'r1'}}),
          200,
          headers: {'content-type': 'application/vnd.freeastro+json'}))
      .things
      .create(const ThingInput(name: 'n', tags: ['a']));
  check(thing.owner?.thingId == 'r1', 'typed +json response');

  try {
    await clientFor((request) => http.Response(
        jsonEncode({'detail': 'Not ready', 'code': 'report_pending',
            'trace_id': 'trace-9'}),
        409,
        headers: {'content-type': 'application/json'})).docs.pdf(jobId: 'j');
    throw StateError('expected a 409');
  } on FreeAstroConflictException catch (error) {
    final body = ErrorResponse.fromJson(error.body! as Map<String, dynamic>);
    check(error.message == 'Not ready', 'error message');
    check(error.code == 'report_pending', 'error code');
    check(error.requestId == 'trace-9', 'trace id');
    check(body.code == 'report_pending', 'typed ErrorResponse');
  }

  try {
    await clientFor((request) => http.Response(
        jsonEncode({'detail': [{'msg': 'size too small'}]}),
        422,
        headers: {'content-type': 'application/json'}))
        .render
        .svg(const RenderRequest(size: 1));
    throw StateError('expected a 422');
  } on FreeAstroValidationException catch (error) {
    check(error.message == 'size too small', 'validation message');
  }

  print('synthetic OK (${operationCalls.length} operations)');
}
''';
