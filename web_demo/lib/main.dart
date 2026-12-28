import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:ledger_app/main.dart' as ledger;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';

import 'browser_stand_ins.dart';
import 'sample_data.dart';

/// Runs the real app in a browser. Everything that needs Android is swapped
/// for a stand-in here, so the app itself needs no web-specific code.
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  IOOverrides.global = MemoryFiles();
  HttpOverrides.global = SameVersionFeed();
  PathProviderPlatform.instance = MemoryPaths();
  SharePlatform.instance = DownloadInsteadOfShare();

  Directory(MemoryPaths.documents).createSync(recursive: true);
  Directory(MemoryPaths.temporary).createSync(recursive: true);
  File('${MemoryPaths.documents}/friends_data.json').writeAsStringSync(
    jsonEncode([for (final f in buildSampleFriends()) f.toJson()]),
  );
  File(
    '${MemoryPaths.documents}/settings.json',
  ).writeAsStringSync(jsonEncode({'isDark': true}));

  ledger.main();
}
