import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:ledger_app/services/apk_delta.dart';

/// CLI utility invoked by `.github/workflows/release.yml` to create and verify
/// self-hosted APK binary delta patches (`LDGDIFF1`).
///
/// Usage:
///   `dart scripts/apk_delta.dart create <oldApk> <newApk> <patchOut>`
///   `dart scripts/apk_delta.dart apply <oldApk> <patchFile> <outApk>`
void main(List<String> args) {
  if (args.length != 4 || (args[0] != 'create' && args[0] != 'apply')) {
    stderr.writeln(
      'Usage:\n'
      '  dart scripts/apk_delta.dart create <oldApk> <newApk> <patchOut>\n'
      '  dart scripts/apk_delta.dart apply <oldApk> <patchFile> <outApk>',
    );
    exit(2);
  }

  final command = args[0];
  if (command == 'create') {
    final oldFile = File(args[1]);
    final newFile = File(args[2]);
    final outFile = File(args[3]);

    if (!oldFile.existsSync()) {
      stderr.writeln('Old file not found: ${oldFile.path}');
      exit(1);
    }
    if (!newFile.existsSync()) {
      stderr.writeln('New file not found: ${newFile.path}');
      exit(1);
    }

    final oldBytes = oldFile.readAsBytesSync();
    final newBytes = newFile.readAsBytesSync();

    final patchBytes = ApkDelta.createPatch(oldBytes, newBytes);

    // Self-verify reconstruction byte-for-byte before writing.
    final verified = ApkDelta.applyPatch(oldBytes, patchBytes);
    if (!_bytesEqual(verified, newBytes)) {
      stderr.writeln('ERROR: Patch self-verification failed!');
      exit(1);
    }

    outFile.parent.createSync(recursive: true);
    outFile.writeAsBytesSync(patchBytes, flush: true);

    final savings = newBytes.isEmpty
        ? 0.0
        : ((1.0 - (patchBytes.length / newBytes.length)) * 100.0);

    stdout.writeln(jsonEncode({
      'oldSize': oldBytes.length,
      'newSize': newBytes.length,
      'patchSize': patchBytes.length,
      'savingsPercent': double.parse(savings.toStringAsFixed(1)),
    }));
  } else {
    final oldBytes = File(args[1]).readAsBytesSync();
    final patchBytes = File(args[2]).readAsBytesSync();
    final reconstructed = ApkDelta.applyPatch(oldBytes, patchBytes);
    final outFile = File(args[3]);
    outFile.parent.createSync(recursive: true);
    outFile.writeAsBytesSync(reconstructed, flush: true);
    stdout.writeln(jsonEncode({'reconstructedSize': reconstructed.length}));
  }
}

bool _bytesEqual(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
