// Generates lib/src/generated/* and test/generated/* from spec/freeastro.json
// (the production spec, normalised by `python3 scripts/spec_sync.py fetch`).
//
//   dart run tool/generate.dart           write the generated files
//   dart run tool/generate.dart --check   fail if they are out of date
//
// Options (used by the synthetic-spec test):
//   --spec <file>          OpenAPI document (default spec/freeastro.json)
//   --root <dir>           directory the output paths are relative to
//   --client-import <uri>  import used by the operation fixtures
import 'dart:convert';
import 'dart:io';

import 'src/generator.dart';

Future<void> main(List<String> args) async {
  final packageRoot = File.fromUri(Platform.script).parent.parent;
  var specPath = '${packageRoot.path}/spec/freeastro.json';
  var outRoot = packageRoot.path;
  var clientImport = 'package:freeastroapi/freeastroapi.dart';
  var check = false;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--check':
        check = true;
      case '--spec':
        specPath = args[++i];
      case '--root':
        outRoot = args[++i];
      case '--client-import':
        clientImport = args[++i];
      default:
        stderr.writeln('Unknown argument ${args[i]}');
        exit(64);
    }
  }

  final spec = jsonDecode(File(specPath).readAsStringSync());
  final output = generate((spec as Map).cast<String, dynamic>(),
      layout: GeneratorLayout(clientImport: clientImport));

  // Format in a scratch directory inside the package so `dart format` uses
  // the package's language version, then compare or copy.
  final scratch =
      Directory('${packageRoot.path}/.dart_tool/freeastro_generate');
  if (scratch.existsSync()) scratch.deleteSync(recursive: true);
  final written = <String, File>{};
  for (final entry in output.files.entries) {
    final file = File('${scratch.path}/${entry.key}')
      ..createSync(recursive: true)
      ..writeAsStringSync(entry.value);
    written[entry.key] = file;
  }
  final format = await Process.run(Platform.resolvedExecutable,
      ['format', '--output=write', ...written.values.map((f) => f.path)]);
  if (format.exitCode != 0) {
    stderr
      ..writeln(format.stdout)
      ..writeln(format.stderr);
    stderr.writeln('dart format failed on the generated code.');
    exit(1);
  }

  final stale = <String>[];
  for (final entry in written.entries) {
    final formatted = entry.value.readAsStringSync();
    final target = File('$outRoot/${entry.key}');
    if (check) {
      if (!target.existsSync() || target.readAsStringSync() != formatted) {
        stale.add(entry.key);
      }
    } else {
      target
        ..createSync(recursive: true)
        ..writeAsStringSync(formatted);
    }
  }
  scratch.deleteSync(recursive: true);

  if (stale.isNotEmpty) {
    stderr.writeln('Out of date: ${stale.join(', ')}. '
        'Run `dart run tool/generate.dart`.');
    exit(1);
  }
  stdout.writeln('${check ? 'Checked' : 'Generated'} '
      '${output.operationCount} operations, ${output.schemaCount} schemas.');
}
