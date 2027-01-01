import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:setup_hooks/setup_hooks.dart';

/// Rebuilds the Core, Helper, Host and CLI and refreshes the existing Windows
/// release bundle without running the Flutter tool. The bundle must already
/// exist from a full `flutter build windows`; this only swaps the files the
/// setup hook owns, like `plugins/setup/cmake/install_core.cmake` does.
Future<void> main(List<String> arguments) async {
  final root = Directory.current.path;
  const target = Target.windowsX64;
  final release = p.join(root, 'build', 'windows', 'x64', 'runner', 'Release');
  if (!Directory(release).existsSync()) {
    throw StateError('no Windows release bundle at $release');
  }
  initLogging(logFile: hookLogPath(root));
  try {
    final config = BuildConfig.load(rootDir: root);
    final dist = await runDist(
      rootDir: root,
      config: config,
      target: target,
      fast: true,
    );
    final coreSha256 = dist.manifest.core.sha256;
    final helper = await buildHelper(
      rootDir: root,
      helperDir: config.helperDir,
      target: target,
      coreSha256: coreSha256,
    );
    final host = await buildHost(rootDir: root, target: target);
    final cli = await buildCli(rootDir: root, target: target);
    final ext = target.executableExtension;
    final files = <String, String>{
      '$coreName$ext': dist.core,
      '$helperName$ext': helper.path,
      windowsHostName: host.path,
      '$cliDir/$cliName$ext': cli.path,
    };
    for (final MapEntry(key: name, value: source) in files.entries) {
      final destination = File(p.join(release, name));
      destination.parent.createSync(recursive: true);
      File(source).copySync(destination.path);
    }
    final manifest = <String, Object?>{
      'coreSha256': coreSha256,
      'files': [...files.keys, 'manifest.json']..sort(),
    };
    File(
      p.join(release, 'manifest.json'),
    ).writeAsStringSync('${jsonEncode(manifest)}\n');
    stdout.writeln('Refreshed $release');
  } finally {
    closeLogging();
  }
}
