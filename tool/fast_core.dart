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
  initLogging(logFile: hookLogPath(root));
  try {
    final report = await buildPlatform(
      BuildRequest(rootDir: root, target: Target.windowsX64),
    );
    final setDir = report.outputDirectory;
    final manifest =
        jsonDecode(File(p.join(setDir, 'manifest.json')).readAsStringSync())
            as Map<String, dynamic>;
    final release = p.join(
      root,
      'build',
      'windows',
      'x64',
      'runner',
      'Release',
    );
    if (!Directory(release).existsSync()) {
      throw StateError('no Windows release bundle at $release');
    }
    for (final name in (manifest['files'] as List).cast<String>()) {
      final source = File(p.join(setDir, name));
      if (!source.existsSync()) {
        throw StateError('$setDir lacks $name, which its manifest lists');
      }
      final destination = File(p.join(release, name));
      destination.parent.createSync(recursive: true);
      source.copySync(destination.path);
    }
    stdout.writeln('Refreshed $release from $setDir');
  } finally {
    closeLogging();
  }
}
