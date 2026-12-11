import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_saas/infrastructure/storage/video_file_cache.dart';
import 'package:gym_saas/presentation/screens/exercise_video_screen.dart';
import 'package:video_player/video_player.dart';

const _path = 'tenants/t/exercises/ex_1/video_1';

void main() {
  late Directory directory;
  late List<String> downloads;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('videos_test');
    downloads = [];
  });
  tearDown(() => directory.delete(recursive: true));

  VideoFileCache cache({
    int bytes = 10,
    int maxBytes = 1000,
    String? contentType = 'video/quicktime',
    Object? error,
    Completer<void>? gate,
  }) =>
      VideoFileCache(
        directory: () async => directory,
        maxBytes: maxBytes,
        contentTypeOf: (_) async => contentType,
        download: (path, localPath) async {
          downloads.add(path);
          await File(localPath).writeAsBytes(List.filled(bytes, 1));
          if (gate != null) await gate.future;
          if (error != null) throw error;
        },
      );

  test('depois de guardado, já não vai à rede', () async {
    final videos = cache();
    expect(await videos.lookup(_path), isNull);

    await videos.store(_path);
    await videos.store(_path);

    final file = await videos.lookup(_path);
    expect(file, isNotNull);
    // Sem a extensão certa o leitor do iOS recusa um ficheiro local.
    expect(file!.path, endsWith('.mov'));
    expect(downloads, [_path]);
  });

  test('um download interrompido não passa por vídeo completo', () async {
    final videos = cache(error: StateError('sem rede'));

    await videos.store(_path);

    expect(await videos.lookup(_path), isNull);
  });

  test('dois pedidos ao mesmo tempo são um download', () async {
    final gate = Completer<void>();
    final videos = cache(gate: gate);

    final first = videos.store(_path);
    await videos.store(_path);
    gate.complete();
    await first;

    expect(downloads, [_path]);
  });

  test('passado o teto, sai o mais antigo', () async {
    final videos = cache(bytes: 60, maxBytes: 100);
    await videos.store(_path);
    final old = (await videos.lookup(_path))!;
    await old.setLastModified(DateTime.now().subtract(const Duration(days: 1)));

    await videos.store('tenants/t/exercises/ex_2/video_1');

    expect(await videos.lookup(_path), isNull);
    expect(await videos.lookup('tenants/t/exercises/ex_2/video_1'), isNotNull);
  });

  test('ao fim de 30 dias volta a descarregar', () async {
    final videos = cache();
    await videos.store(_path);
    await (await videos.lookup(_path))!
        .setLastModified(DateTime.now().subtract(const Duration(days: 31)));

    expect(await videos.lookup(_path), isNull);
  });

  test('um formato desconhecido não se guarda', () async {
    final videos = cache(contentType: null);
    await videos.store(_path);
    expect(downloads, isEmpty);
  });

  test('só conta como recebido quando chegou todo', () {
    VideoPlayerValue value(int bufferedSeconds) => VideoPlayerValue(
          duration: const Duration(seconds: 20),
          isInitialized: true,
          buffered: [
            DurationRange(Duration.zero, Duration(seconds: bufferedSeconds)),
          ],
        );

    expect(isFullyLoaded(value(5)), isFalse);
    expect(isFullyLoaded(value(20)), isTrue);
    expect(isFullyLoaded(value(5).copyWith(isCompleted: true)), isTrue);
  });
}
