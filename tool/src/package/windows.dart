import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:fl_clash/common/release_asset.dart';
import 'package:path/path.dart' as p;

import 'context.dart';
import 'steps.dart';

String windowsBundlePath(PackageContext context) {
  final flutterArch = context.arch == ReleaseArch.arm64 ? 'arm64' : 'x64';
  return context.path('build/windows/$flutterArch/runner/Release');
}

final _placeholder = RegExp(r'\{\{([A-Z_]+)\}\}');

/// Fills `{{NAME}}` placeholders; Inno Setup's own `{constant}` and `{{`
/// escapes never take that shape, so they pass through.
String renderInnoScript(String template, Map<String, String> variables) {
  final rendered = template.replaceAllMapped(_placeholder, (match) {
    final value = variables[match[1]];
    if (value == null) {
      throw PackageError(
        'inno_setup.iss uses {{${match[1]}}}, which has no value',
      );
    }
    return value;
  });
  if (rendered.contains('{%')) {
    throw const PackageError('inno_setup.iss still holds a {% %} tag');
  }
  return rendered;
}

String isccPath() {
  final configured = Platform.environment['INNO_SETUP_PATH'];
  for (final dir in [?configured, r'C:\Program Files (x86)\Inno Setup 6']) {
    final iscc = p.join(dir, 'ISCC.exe');
    if (File(iscc).existsSync()) return iscc;
  }
  return 'iscc';
}

Map<String, String> innoVariables(
  PackageContext context,
  Map<String, dynamic> config, {
  required String sourceDir,
  required String outputBaseName,
}) {
  final appName = config['app_name'] as String;
  return {
    'APP_ID': config['app_id'] as String,
    'APP_NAME': appName,
    'APP_VERSION': context.installedVersion,
    'DISPLAY_NAME': config['display_name'] as String,
    'PUBLISHER_NAME': config['publisher'] as String,
    'PUBLISHER_URL': config['publisher_url'] as String,
    'INSTALL_DIR_NAME':
        config['install_dir_name'] as String? ?? '{autopf64}\\$appName',
    'EXECUTABLE_NAME': config['executable_name'] as String,
    'OUTPUT_BASE_FILENAME': outputBaseName,
    'COMPRESSION':
        Platform.environment['FLCLASH_WINDOWS_COMPRESSION'] ?? 'lzma',
    'COMPRESSION_THREADS': _compressionThreadsDirective(),
    'SOURCE_DIR': sourceDir,
    'SETUP_ICON_FILE': context.path(config['setup_icon_file'] as String),
    'CHINESE_SIMPLIFIED_MESSAGES': p.join(
      context.root,
      'windows',
      'packaging',
      'exe',
      'ChineseSimplified.isl',
    ),
    'ARCH': context.arch == ReleaseArch.arm64 ? 'arm64' : 'x64',
  };
}

String _compressionThreadsDirective() {
  final value = int.tryParse(
    Platform.environment['FLCLASH_WINDOWS_COMPRESSION_THREADS'] ?? '',
  );
  return value != null && value > 0 ? 'LZMANumBlockThreads=$value' : '';
}

TargetPlan planExe(PackageContext context) {
  final config = context.makeConfig('exe');
  final name = context.assetName(context.arch, 'exe', form: ReleaseForm.setup);
  final baseName = p.basenameWithoutExtension(name);
  final script = context.outputPath('$baseName.iss');
  final template = context.path(
    'windows/packaging/exe/${config['script_template']}',
  );

  return TargetPlan(
    steps: [
      Task('render $script', () async {
        final content = renderInnoScript(
          File(template).readAsStringSync(),
          innoVariables(
            context,
            config,
            sourceDir: windowsBundlePath(context),
            outputBaseName: baseName,
          ),
        );
        File(script).writeAsBytesSync(utf8.encode('\uFEFF$content'));
      }),
      Command(isccPath(), [script]),
      Task('remove $script', () async {
        File(script).deleteSync();
      }),
    ],
    artifacts: [
      PlannedArtifact(name: name, arch: context.arch, form: ReleaseForm.setup),
    ],
  );
}

TargetPlan planZip(PackageContext context) {
  final name = context.assetName(
    context.arch,
    'zip',
    form: ReleaseForm.portable,
  );
  final bundle = windowsBundlePath(context);
  return TargetPlan(
    steps: [
      Task(
        'zip the contents of $bundle into ${context.outputPath(name)}',
        () async {
          const level = ZipFileEncoder.gzip;
          final encoder = ZipFileEncoder()
            ..create(context.outputPath(name), level: level);
          await encoder.addDirectory(
            Directory(bundle),
            includeDirName: false,
            level: level,
          );
          await encoder.addFile(
            File(context.path('windows/packaging/zip/README.txt')),
            'portable/README.txt',
            level,
          );
          await encoder.close();
        },
      ),
    ],
    artifacts: [
      PlannedArtifact(
        name: name,
        arch: context.arch,
        form: ReleaseForm.portable,
      ),
    ],
  );
}
