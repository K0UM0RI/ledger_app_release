import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:js_interop';

import 'package:file/memory.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:web/web.dart' as web;

/// Keeps files in memory, so reloading the page starts over.
base class MemoryFiles extends IOOverrides {
  final _files = MemoryFileSystem();

  @override
  File createFile(String path) => _files.file(path);

  @override
  Directory createDirectory(String path) => _files.directory(path);
}

class MemoryPaths extends PathProviderPlatform {
  static const documents = '/documents';
  static const temporary = '/temporary';

  @override
  Future<String?> getApplicationDocumentsPath() async => documents;

  @override
  Future<String?> getTemporaryPath() async => temporary;
}

/// Browsers have no Android share sheet, so shared files are downloaded.
class DownloadInsteadOfShare extends SharePlatform {
  @override
  Future<ShareResult> share(ShareParams params) async {
    for (final shared in params.files ?? const []) {
      final file = File(shared.path);
      final blob = web.Blob(
        [file.readAsBytesSync().toJS].toJS,
        web.BlobPropertyBag(type: 'application/pdf'),
      );
      final url = web.URL.createObjectURL(blob);
      web.HTMLAnchorElement()
        ..href = url
        ..download = file.uri.pathSegments.last
        ..click();
      Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
    }
    return const ShareResult('', ShareResultStatus.success);
  }
}

/// Answers the update check with the running version, so the demo reports that
/// it is up to date and never tries to download an APK.
class SameVersionFeed extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FeedClient();
}

class _FeedClient implements HttpClient {
  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FeedRequest();

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FeedRequest implements HttpClientRequest {
  @override
  final HttpHeaders headers = _FeedHeaders();

  @override
  Future<HttpClientResponse> close() async {
    final info = await PackageInfo.fromPlatform();
    return _FeedResponse(
      jsonEncode({
        'version': info.version,
        'buildNumber': int.tryParse(info.buildNumber) ?? 0,
      }),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FeedHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FeedResponse extends Stream<List<int>> implements HttpClientResponse {
  _FeedResponse(this._body);

  final String _body;

  @override
  int get statusCode => HttpStatus.ok;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(utf8.encode(_body)).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
