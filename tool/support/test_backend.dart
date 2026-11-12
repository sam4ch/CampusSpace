import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A real server on an ephemeral port, with a private DB under ignored .local/.
class TestBackend {
  TestBackend._(this.serverRoot, this.environment, this.process, this.baseUrl);
  final String serverRoot;
  final Map<String, String> environment;
  final Process process;
  final String baseUrl;
  bool _stopped = false;

  static Future<TestBackend> start(String projectRoot) async {
    final serverRoot = '$projectRoot/server';
    final run = Directory(
      '$serverRoot/.local/repository-test-${DateTime.now().microsecondsSinceEpoch}',
    )..createSync(recursive: true);
    final environment = <String, String>{
      'DB_PATH': '${run.path}/app.db',
      'UPLOAD_DIR': '${run.path}/uploads',
      'PORT': '0',
      'JWT_SECRET': 'isolated-repository-test-secret',
      'DART_SUPPRESS_ANALYTICS': 'true',
      'PATH':
          '$serverRoot/.local${Platform.isWindows ? ';' : ':'}${Platform.environment['PATH'] ?? ''}',
    };
    final ready = Completer<String>();
    final process = await Process.start(
      Platform.resolvedExecutable,
      ['bin/server.dart'],
      workingDirectory: serverRoot,
      environment: environment,
    );
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (line.startsWith('Backend listening on ') && !ready.isCompleted) {
            ready.complete(line.substring('Backend listening on '.length));
          }
        });
    process.stderr.transform(utf8.decoder).listen(stderr.write);
    unawaited(
      process.exitCode.then((code) {
        if (!ready.isCompleted) {
          ready.completeError(
            StateError('Server exited before startup: $code'),
          );
        }
      }),
    );
    try {
      return TestBackend._(
        serverRoot,
        environment,
        process,
        await ready.future.timeout(const Duration(seconds: 20)),
      );
    } catch (_) {
      process.kill();
      await process.exitCode.timeout(const Duration(seconds: 10));
      rethrow;
    }
  }

  Future<void> command(String script, [List<String> args = const []]) async {
    final result = await Process.run(
      Platform.resolvedExecutable,
      [script, ...args],
      workingDirectory: serverRoot,
      environment: environment,
    );
    if (result.exitCode != 0) {
      throw StateError('$script failed: ${result.stderr}');
    }
  }

  Future<void> stop() async {
    if (_stopped) return;
    process.kill();
    await process.exitCode.timeout(const Duration(seconds: 10));
    _stopped = true;
  }
}
