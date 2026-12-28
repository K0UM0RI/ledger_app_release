import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_app/services/update_service.dart';
import '../scripts/release_metadata.dart';

void main() {
  group('release_metadata pure helpers', () {
    test('sha256Hex matches NIST test vectors', () {
      expect(
        sha256Hex(utf8.encode('')),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test(
      'bumpPubspecVersion handles patch, minor, major, none, and invalid',
      () {
        const sample = 'name: ledger_app\nversion: 1.5.3+1017\n';

        final patch = bumpPubspecVersion(sample, 'patch');
        expect(patch.version, '1.5.4');
        expect(patch.buildNumber, 1018);
        expect(patch.updatedContent, contains('version: 1.5.4+1018'));

        final minor = bumpPubspecVersion(sample, 'minor');
        expect(minor.version, '1.6.0');
        expect(minor.buildNumber, 1018);
        expect(minor.updatedContent, contains('version: 1.6.0+1018'));

        final major = bumpPubspecVersion(sample, 'major');
        expect(major.version, '2.0.0');
        expect(major.buildNumber, 1018);
        expect(major.updatedContent, contains('version: 2.0.0+1018'));

        final none = bumpPubspecVersion(sample, 'none');
        expect(none.version, '1.5.3');
        expect(none.buildNumber, 1017);
        expect(none.updatedContent, sample);

        expect(
          () => bumpPubspecVersion(sample, 'invalid'),
          throwsArgumentError,
        );

        final synced = syncPubspecVersion(sample, '1.6.1', 1019);
        expect(synced, contains('version: 1.6.1+1019'));
      },
    );

    test('renderTemplate replaces tokens', () {
      expect(
        renderTemplate('Ledger v{{VERSION}} ({{BUILD_NUMBER}})', {
          'VERSION': '1.6.0',
          'BUILD_NUMBER': '1018',
        }),
        'Ledger v1.6.0 (1018)',
      );
    });

    test('buildGitHubReleaseBody formats APKs and delta patches tables', () {
      final body = buildGitHubReleaseBody(
        version: '1.6.0',
        buildNumber: 1018,
        releaseNotes: 'UI refresh release',
        apksMetadata: {
          'arm64-v8a': {
            'url':
                'https://github.com/K0UM0RI/ledger_app_release/releases/download/v1.6.0/ledger-v1.6.0-arm64-v8a.apk',
            'sha256': 'abc123',
            'size': 10 * 1024 * 1024,
          },
        },
        patchesList: [
          {
            'abi': 'arm64-v8a',
            'fromVersion': '1.5.3',
            'baseSha256': 'oldsha',
            'targetSha256': 'abc123',
            'url':
                'https://github.com/K0UM0RI/ledger_app_release/releases/download/v1.6.0/ledger-patch-v1.5.3-to-v1.6.0-arm64-v8a.ldgpatch',
            'size': 1024 * 1024,
          },
        ],
      );

      expect(body, contains('## Ledger v1.6.0 (Build 1018)'));
      expect(body, contains('UI refresh release'));
      expect(body, contains('ledger-v1.6.0-arm64-v8a.apk'));
      expect(body, contains('10.00 MB'));
      expect(body, contains('`abc123`'));
      expect(body, contains('### Delta OTA Patches'));
      expect(
        body,
        contains('ledger-patch-v1.5.3-to-v1.6.0-arm64-v8a.ldgpatch'),
      );
      expect(body, contains('1.00 MB'));
    });

    test(
      'stageRelease writes compatible version.json and renders templates',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'ledger_stage_test_',
        );
        addTearDown(() {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });

        final apkDir = Directory('${tempDir.path}/apks')..createSync();
        final prevDir = Directory('${tempDir.path}/prev')..createSync();
        final outDir = Directory('${tempDir.path}/out');
        final tplDir = Directory('${tempDir.path}/scripts/templates')
          ..createSync(recursive: true);

        await File(
          '${apkDir.path}/app-arm64-v8a-release.apk',
        ).writeAsBytes(utf8.encode('fake-arm64-apk'));
        await File(
          '${tplDir.path}/README.md',
        ).writeAsString('App {{VERSION}} {{APK_NAME}} {{DOWNLOAD_URL}}');
        await File(
          '${tplDir.path}/LICENSE',
        ).writeAsString('MIT {{COPYRIGHT_YEAR}} {{COPYRIGHT_HOLDER}}');
        await File(
          '${tplDir.path}/site_index.html',
        ).writeAsString('<h1>v{{VERSION}}</h1>');
        await File(
          '${tplDir.path}/site_privacy.html',
        ).writeAsString('<p>P</p>');
        await File('${tplDir.path}/site_terms.html').writeAsString('<p>T</p>');

        await stageRelease(
          version: '1.6.0',
          buildNumber: 1018,
          repo: 'K0UM0RI/ledger_app_release',
          apkDir: apkDir,
          prevDir: prevDir,
          outDir: outDir,
          releaseNotes: 'Test release notes',
          repoDir: tempDir,
          copyrightHolder: 'K0UM0RI',
          copyrightYear: '2026',
          generateDeltas: false,
        );

        final versionJsonMap =
            jsonDecode(
                  await File('${tempDir.path}/version.json').readAsString(),
                )
                as Map<String, dynamic>;
        final parsed = UpdateService.parseVersionJson(
          json: versionJsonMap,
          currentVersion: '1.5.3',
          currentBuildNumber: 1017,
          device: const DeviceUpdateInfo(
            primaryAbi: 'arm64-v8a',
            supportedAbis: ['arm64-v8a'],
            sourceApkPath: '',
            installedApkSha256: '',
          ),
        );
        expect(parsed.hasUpdate, isTrue);
        expect(parsed.latestVersion, '1.6.0');
        expect(parsed.latestBuildNumber, 1018);
        expect(parsed.selectedAbi, 'arm64-v8a');
        expect(parsed.releaseNotes, 'Test release notes');
        expect(parsed.fullApkSha256, sha256Hex(utf8.encode('fake-arm64-apk')));

        expect(
          await File('${outDir.path}/ledger-v1.6.0-arm64-v8a.apk').exists(),
          isTrue,
        );
        expect(
          await File('${outDir.path}/release_notes.md').readAsString(),
          contains('## Ledger v1.6.0 (Build 1018)'),
        );
        expect(
          await File('${tempDir.path}/README.md').readAsString(),
          contains('App 1.6.0 ledger-v1.6.0-arm64-v8a.apk'),
        );
        expect(
          await File('${tempDir.path}/LICENSE').readAsString(),
          'MIT 2026 K0UM0RI',
        );
        expect(
          await File('${tempDir.path}/docs/index.html').readAsString(),
          '<h1>v1.6.0</h1>',
        );
        expect(await File('${tempDir.path}/docs/.nojekyll').exists(), isTrue);
      },
    );
  });
}
