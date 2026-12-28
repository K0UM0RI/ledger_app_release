import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Cross-platform release metadata, SHA-256, version bump, delta patch, and
/// documentation generator used by `.github/workflows/release.yml`.
///
/// Subcommands:
///   `dart run scripts/release_metadata.dart bump --type <patch|minor|major|none> [--pubspec pubspec.yaml]`
///   `dart run scripts/release_metadata.dart stage --version X.Y.Z --build N --repo OWNER/REPO --apk-dir DIR --prev-dir DIR --out-dir DIR --release-notes TEXT [--prev-version P] [--repo-dir .] [--copyright-holder K0UM0RI] [--copyright-year YYYY]`
const List<String> supportedAbis = <String>[
  'arm64-v8a',
  'armeabi-v7a',
  'x86_64',
];

const Map<String, String> _abiNotes = <String, String>{
  'arm64-v8a': 'Recommended for most modern Android phones (64-bit ARM)',
  'armeabi-v7a': 'Older 32-bit ARM Android devices',
  'x86_64': 'Android emulators / x86_64 devices',
};

const List<int> _sha256K = <int>[
  0x428a2f98,
  0x71374491,
  0xb5c0fbcf,
  0xe9b5dba5,
  0x3956c25b,
  0x59f111f1,
  0x923f82a4,
  0xab1c5ed5,
  0xd807aa98,
  0x12835b01,
  0x243185be,
  0x550c7dc3,
  0x72be5d74,
  0x80deb1fe,
  0x9bdc06a7,
  0xc19bf174,
  0xe49b69c1,
  0xefbe4786,
  0x0fc19dc6,
  0x240ca1cc,
  0x2de92c6f,
  0x4a7484aa,
  0x5cb0a9dc,
  0x76f988da,
  0x983e5152,
  0xa831c66d,
  0xb00327c8,
  0xbf597fc7,
  0xc6e00bf3,
  0xd5a79147,
  0x06ca6351,
  0x14292967,
  0x27b70a85,
  0x2e1b2138,
  0x4d2c6dfc,
  0x53380d13,
  0x650a7354,
  0x766a0abb,
  0x81c2c92e,
  0x92722c85,
  0xa2bfe8a1,
  0xa81a664b,
  0xc24b8b70,
  0xc76c51a3,
  0xd192e819,
  0xd6990624,
  0xf40e3585,
  0x106aa070,
  0x19a4c116,
  0x1e376c08,
  0x2748774c,
  0x34b0bcb5,
  0x391c0cb3,
  0x4ed8aa4a,
  0x5b9cca4f,
  0x682e6ff3,
  0x748f82ee,
  0x78a5636f,
  0x84c87814,
  0x8cc70208,
  0x90befffa,
  0xa4506ceb,
  0xbef9a3f7,
  0xc67178f2,
];

int _rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

/// Computes lowercase hex SHA-256 digest (FIPS 180-4) using pure Dart.
String sha256Hex(List<int> bytes) {
  final msgLen = bytes.length;
  final bitLen = msgLen * 8;
  final padLen = ((56 - ((msgLen + 1) % 64)) + 64) % 64;
  final totalLen = msgLen + 1 + padLen + 8;

  final padded = Uint8List(totalLen);
  padded.setRange(0, msgLen, bytes);
  padded[msgLen] = 0x80;

  final view = ByteData.sublistView(padded);
  // Write 64-bit big-endian bit length safely across JS/VM.
  view.setUint32(
    totalLen - 8,
    (bitLen ~/ 0x100000000) & 0xffffffff,
    Endian.big,
  );
  view.setUint32(totalLen - 4, bitLen & 0xffffffff, Endian.big);

  var h0 = 0x6a09e667;
  var h1 = 0xbb67ae85;
  var h2 = 0x3c6ef372;
  var h3 = 0xa54ff53a;
  var h4 = 0x510e527f;
  var h5 = 0x9b05688c;
  var h6 = 0x1f83d9ab;
  var h7 = 0x5be0cd19;

  final w = Uint32List(64);
  for (var offset = 0; offset < totalLen; offset += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = view.getUint32(offset + i * 4, Endian.big);
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }

    var a = h0;
    var b = h1;
    var c = h2;
    var d = h3;
    var e = h4;
    var f = h5;
    var g = h6;
    var h = h7;

    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final temp1 = (h + s1 + ch + _sha256K[i] + w[i]) & 0xffffffff;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xffffffff;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }

    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
    h5 = (h5 + f) & 0xffffffff;
    h6 = (h6 + g) & 0xffffffff;
    h7 = (h7 + h) & 0xffffffff;
  }

  String wordHex(int v) => v.toRadixString(16).padLeft(8, '0');
  return '${wordHex(h0)}${wordHex(h1)}${wordHex(h2)}${wordHex(h3)}'
      '${wordHex(h4)}${wordHex(h5)}${wordHex(h6)}${wordHex(h7)}';
}

/// Computes lowercase hex SHA-256 checksum for [file].
Future<String> sha256FileHex(File file) async {
  return sha256Hex(await file.readAsBytes());
}

final RegExp _pubspecVersionRegex = RegExp(
  r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$',
  multiLine: true,
);

/// Parses `version: X.Y.Z+N` from `pubspec.yaml` content.
({String version, int buildNumber}) parsePubspecVersion(String pubspecContent) {
  final match = _pubspecVersionRegex.firstMatch(pubspecContent);
  if (match == null) {
    throw const FormatException(
      'Could not find "version: X.Y.Z+N" line in pubspec.yaml.',
    );
  }
  return (version: match.group(1)!, buildNumber: int.parse(match.group(2)!));
}

/// Bumps `version: X.Y.Z+N` according to [bumpType] (`patch`, `minor`, `major`, `none`).
({String version, int buildNumber, String updatedContent}) bumpPubspecVersion(
  String pubspecContent,
  String bumpType,
) {
  final normalized = bumpType.trim().toLowerCase();
  final current = parsePubspecVersion(pubspecContent);
  if (normalized == 'none') {
    return (
      version: current.version,
      buildNumber: current.buildNumber,
      updatedContent: pubspecContent,
    );
  }

  final parts = current.version.split('.').map(int.parse).toList();
  var major = parts[0];
  var minor = parts[1];
  var patch = parts[2];

  switch (normalized) {
    case 'patch':
      patch += 1;
    case 'minor':
      minor += 1;
      patch = 0;
    case 'major':
      major += 1;
      minor = 0;
      patch = 0;
    default:
      throw ArgumentError.value(
        bumpType,
        'bumpType',
        'Expected one of: patch, minor, major, none.',
      );
  }

  final nextVersion = '$major.$minor.$patch';
  final nextBuild = current.buildNumber + 1;
  final updatedContent = pubspecContent.replaceFirst(
    _pubspecVersionRegex,
    'version: $nextVersion+$nextBuild',
  );
  return (
    version: nextVersion,
    buildNumber: nextBuild,
    updatedContent: updatedContent,
  );
}

/// Replaces `version: X.Y.Z+N` in [pubspecContent] with [version]+[buildNumber].
String syncPubspecVersion(
  String pubspecContent,
  String version,
  int buildNumber,
) {
  parsePubspecVersion(pubspecContent);
  return pubspecContent.replaceFirst(
    _pubspecVersionRegex,
    'version: $version+$buildNumber',
  );
}

/// Replaces `{{KEY}}` placeholders with values from [tokens].
String renderTemplate(String template, Map<String, String> tokens) {
  var result = template;
  for (final entry in tokens.entries) {
    result = result.replaceAll('{{${entry.key}}}', entry.value);
  }
  return result;
}

/// Formats byte counts as megabytes (`12.34 MB`).
String _formatMb(int bytes) =>
    '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';

/// Builds the GitHub Release markdown body with APK & delta patch tables.
String buildGitHubReleaseBody({
  required String version,
  required int buildNumber,
  required String releaseNotes,
  required Map<String, Map<String, Object>> apksMetadata,
  required List<Map<String, Object>> patchesList,
}) {
  final heading = buildNumber > 0
      ? '## Ledger v$version (Build $buildNumber)'
      : '## Ledger v$version';
  final summary = releaseNotes.trim().isEmpty
      ? 'Release v$version.'
      : releaseNotes.trim();

  final lines = <String>[
    heading,
    '',
    summary,
    '',
    '### Downloads & Checksums (SHA-256)',
    '',
    '| File | Architecture | Size | SHA-256 |',
    '| :--- | :--- | ---: | :--- |',
  ];

  for (final entry in apksMetadata.entries) {
    final abi = entry.key;
    final meta = entry.value;
    final url = meta['url'] as String;
    final fileName = url.split('/').last;
    final sizeMb = _formatMb(meta['size'] as int);
    final sha = meta['sha256'] as String;
    final note = _abiNotes[abi] ?? 'Android APK';
    lines.add('| `$fileName` | $abi - $note | $sizeMb | `$sha` |');
  }

  if (patchesList.isNotEmpty) {
    lines.addAll([
      '',
      '### Delta OTA Patches',
      '',
      '`.ldgpatch` files are used automatically by the in-app OTA updater to minimize download size when updating from the previous version:',
      '',
      '| Patch File | Size | Target APK SHA-256 |',
      '| :--- | ---: | :--- |',
    ]);
    for (final patch in patchesList) {
      final url = patch['url'] as String;
      final patchFile = url.split('/').last;
      final patchMb = _formatMb(patch['size'] as int);
      final targetSha = patch['targetSha256'] as String;
      lines.add('| `$patchFile` | $patchMb | `$targetSha` |');
    }
  }

  return '${lines.join('\n')}\n';
}

/// Stages split APKs, generates optional `.ldgpatch` deltas, writes `version.json`,
/// renders `README.md`, `LICENSE`, `docs/`, and writes `release_notes.md`.
Future<Map<String, Object>> stageRelease({
  required String version,
  required int buildNumber,
  required String repo,
  required Directory apkDir,
  required Directory prevDir,
  required Directory outDir,
  required String releaseNotes,
  String prevVersion = '',
  Directory? repoDir,
  String copyrightHolder = 'K0UM0RI',
  String? copyrightYear,
  bool generateDeltas = true,
}) async {
  final rootDir = repoDir ?? Directory.current;
  final effectiveYear = copyrightYear ?? DateTime.now().year.toString();
  final downloadBaseUrl =
      'https://github.com/$repo/releases/download/v$version';
  final releasesUrl = 'https://github.com/$repo/releases/tag/v$version';

  if (outDir.existsSync()) {
    outDir.deleteSync(recursive: true);
  }
  outDir.createSync(recursive: true);

  final builtAbis = <String, File>{};
  for (final abi in supportedAbis) {
    final candidate = File(
      '${apkDir.path}${Platform.pathSeparator}app-$abi-release.apk',
    );
    if (candidate.existsSync()) {
      builtAbis[abi] = candidate;
    }
  }
  if (builtAbis.isEmpty) {
    throw StateError('No split release APKs found in ${apkDir.path}');
  }

  final primaryAbi = builtAbis.containsKey('arm64-v8a')
      ? 'arm64-v8a'
      : builtAbis.keys.first;
  final publicApkName = 'ledger-v$version-$primaryAbi.apk';
  final downloadUrl = '$downloadBaseUrl/$publicApkName';

  final apksMetadata = <String, Map<String, Object>>{};
  final patchesList = <Map<String, Object>>[];
  final deltaScript = File(
    '${rootDir.path}${Platform.pathSeparator}scripts${Platform.pathSeparator}apk_delta.dart',
  );

  for (final entry in builtAbis.entries) {
    final abi = entry.key;
    final srcApk = entry.value;
    final abiApkName = 'ledger-v$version-$abi.apk';
    final dstApk = File('${outDir.path}${Platform.pathSeparator}$abiApkName');
    await srcApk.copy(dstApk.path);

    final newSize = await dstApk.length();
    final newSha = await sha256FileHex(dstApk);
    apksMetadata[abi] = <String, Object>{
      'url': '$downloadBaseUrl/$abiApkName',
      'sha256': newSha,
      'size': newSize,
    };

    if (generateDeltas &&
        deltaScript.existsSync() &&
        prevVersion.isNotEmpty &&
        prevVersion != version &&
        prevDir.existsSync()) {
      File? prevAbiApk;
      for (final entity in prevDir.listSync()) {
        if (entity is File && entity.path.endsWith('-$abi.apk')) {
          prevAbiApk = entity;
          break;
        }
      }
      if (prevAbiApk == null) {
        final legacy = File(
          '${prevDir.path}${Platform.pathSeparator}ledger-v$prevVersion.apk',
        );
        if (legacy.existsSync()) {
          prevAbiApk = legacy;
        }
      }

      if (prevAbiApk != null) {
        final patchName =
            'ledger-patch-v$prevVersion-to-v$version-$abi.ldgpatch';
        final patchFile = File(
          '${outDir.path}${Platform.pathSeparator}$patchName',
        );
        final result = await Process.run(Platform.resolvedExecutable, <String>[
          deltaScript.path,
          'create',
          prevAbiApk.path,
          dstApk.path,
          patchFile.path,
        ], workingDirectory: rootDir.path);
        if (result.exitCode == 0 && patchFile.existsSync()) {
          final patchSize = await patchFile.length();
          if (patchSize < newSize * 0.85) {
            final baseSha = await sha256FileHex(prevAbiApk);
            patchesList.add(<String, Object>{
              'abi': abi,
              'fromVersion': prevVersion,
              'baseSha256': baseSha,
              'targetSha256': newSha,
              'url': '$downloadBaseUrl/$patchName',
              'size': patchSize,
            });
          } else {
            patchFile.deleteSync();
          }
        } else if (patchFile.existsSync()) {
          patchFile.deleteSync();
        }
      }
    }
  }

  final versionMeta = <String, Object>{
    'version': version,
    'buildNumber': buildNumber,
    'downloadUrl': downloadUrl,
    'releaseNotes': releaseNotes,
    'apks': apksMetadata,
    'patches': patchesList,
  };

  final encoder = const JsonEncoder.withIndent('  ');
  final versionJsonFile = File(
    '${rootDir.path}${Platform.pathSeparator}version.json',
  );
  await versionJsonFile.writeAsString('${encoder.convert(versionMeta)}\n');

  final tokens = <String, String>{
    'VERSION': version,
    'BUILD_NUMBER': buildNumber.toString(),
    'APK_NAME': publicApkName,
    'DOWNLOAD_URL': downloadUrl,
    'RELEASES_URL': releasesUrl,
    'RELEASE_NOTES': releaseNotes,
    'COPYRIGHT_YEAR': effectiveYear,
    'COPYRIGHT_HOLDER': copyrightHolder,
  };

  final templatesDir = Directory(
    '${rootDir.path}${Platform.pathSeparator}scripts${Platform.pathSeparator}templates',
  );

  Future<void> writeFromTemplate(String templateName, String outputPath) async {
    final tpl = File(
      '${templatesDir.path}${Platform.pathSeparator}$templateName',
    );
    if (!tpl.existsSync()) return;
    final rendered = renderTemplate(await tpl.readAsString(), tokens);
    final outFile = File(outputPath);
    outFile.parent.createSync(recursive: true);
    await outFile.writeAsString(rendered);
  }

  await writeFromTemplate(
    'README.md',
    '${rootDir.path}${Platform.pathSeparator}README.md',
  );
  await writeFromTemplate(
    'LICENSE',
    '${rootDir.path}${Platform.pathSeparator}LICENSE',
  );

  final docsDir = Directory('${rootDir.path}${Platform.pathSeparator}docs');
  docsDir.createSync(recursive: true);
  await File(
    '${docsDir.path}${Platform.pathSeparator}.nojekyll',
  ).writeAsString('');
  await writeFromTemplate(
    'site_index.html',
    '${docsDir.path}${Platform.pathSeparator}index.html',
  );
  await writeFromTemplate(
    'site_privacy.html',
    '${docsDir.path}${Platform.pathSeparator}privacy.html',
  );
  await writeFromTemplate(
    'site_terms.html',
    '${docsDir.path}${Platform.pathSeparator}terms.html',
  );

  final releaseNotesBody = buildGitHubReleaseBody(
    version: version,
    buildNumber: buildNumber,
    releaseNotes: releaseNotes,
    apksMetadata: apksMetadata,
    patchesList: patchesList,
  );
  await File(
    '${outDir.path}${Platform.pathSeparator}release_notes.md',
  ).writeAsString(releaseNotesBody);

  return versionMeta;
}

Map<String, String> _parseFlags(List<String> args) {
  final flags = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (!arg.startsWith('--')) continue;
    final key = arg.substring(2);
    if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
      flags[key] = args[i + 1];
      i++;
    } else {
      flags[key] = 'true';
    }
  }
  return flags;
}

String _requireFlag(Map<String, String> flags, String key) {
  final value = flags[key];
  if (value == null || value.isEmpty) {
    throw ArgumentError('Missing required option --$key');
  }
  return value;
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'Usage:\n'
      '  dart run scripts/release_metadata.dart bump --type <patch|minor|major|none> [--pubspec pubspec.yaml]\n'
      '  dart run scripts/release_metadata.dart stage --version X.Y.Z --build N --repo OWNER/REPO --apk-dir DIR --prev-dir DIR --out-dir DIR --release-notes TEXT [--prev-version P] [--repo-dir .] [--copyright-holder K0UM0RI] [--copyright-year YYYY]',
    );
    exit(2);
  }

  final command = args.first;
  final flags = _parseFlags(args.sublist(1));

  try {
    switch (command) {
      case 'bump':
        final bumpType = _requireFlag(flags, 'type');
        final pubspecPath = flags['pubspec'] ?? 'pubspec.yaml';
        final pubspecFile = File(pubspecPath);
        final content = await pubspecFile.readAsString();
        final result = bumpPubspecVersion(content, bumpType);
        if (bumpType.trim().toLowerCase() != 'none') {
          await pubspecFile.writeAsString(result.updatedContent);
          final webDemoPubspec = File(
            '${pubspecFile.parent.path}${Platform.pathSeparator}web_demo${Platform.pathSeparator}pubspec.yaml',
          );
          if (webDemoPubspec.existsSync()) {
            final demoContent = await webDemoPubspec.readAsString();
            await webDemoPubspec.writeAsString(
              syncPubspecVersion(
                demoContent,
                result.version,
                result.buildNumber,
              ),
            );
          }
        }
        stdout.writeln(
          jsonEncode(<String, Object>{
            'version': result.version,
            'buildNumber': result.buildNumber,
          }),
        );
      case 'stage':
        final meta = await stageRelease(
          version: _requireFlag(flags, 'version'),
          buildNumber: int.parse(_requireFlag(flags, 'build')),
          repo: _requireFlag(flags, 'repo'),
          apkDir: Directory(_requireFlag(flags, 'apk-dir')),
          prevDir: Directory(_requireFlag(flags, 'prev-dir')),
          outDir: Directory(_requireFlag(flags, 'out-dir')),
          releaseNotes: flags['release-notes'] ?? '',
          prevVersion: flags['prev-version'] ?? '',
          repoDir: Directory(flags['repo-dir'] ?? '.'),
          copyrightHolder: flags['copyright-holder'] ?? 'K0UM0RI',
          copyrightYear: flags['copyright-year'],
        );
        stdout.writeln(jsonEncode(meta));
      default:
        stderr.writeln('Unknown subcommand: $command');
        exit(2);
    }
  } catch (err) {
    stderr.writeln('ERROR: $err');
    exit(1);
  }
}
