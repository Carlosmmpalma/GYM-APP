import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../core/utils/firebase_error_text.dart';
import '../../application/providers/training_providers.dart';
import '../../domain/entities/exercise.dart';

/// Fase 8 (UC03/UC15) — reproduz o vídeo demonstrativo de um
/// exercício. Resolve a URL de download em runtime
/// (`StorageRepository.getDownloadUrl`, nunca guardada — pode expirar/
/// depender de token, `videoPath` é a única coisa persistida).
class ExerciseVideoScreen extends ConsumerStatefulWidget {
  const ExerciseVideoScreen({super.key, required this.exercise});

  final Exercise exercise;

  @override
  ConsumerState<ExerciseVideoScreen> createState() =>
      _ExerciseVideoScreenState();
}

class _ExerciseVideoScreenState extends ConsumerState<ExerciseVideoScreen> {
  VideoPlayerController? _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final path = widget.exercise.videoPath!;
      final cache = ref.read(videoFileCacheProvider);
      final storage = ref.read(storageRepositoryProvider);
      final cached = await cache.lookup(path);
      if (cached != null) {
        try {
          await _start(VideoPlayerController.file(cached));
          return;
        } catch (_) {
          // Um ficheiro local que não abre não pode impedir de ver o
          // vídeo: deita-se fora e segue-se pela rede.
          await cache.evict(path);
        }
      }
      if (!mounted) return;

      final url = await storage.getDownloadUrl(path);
      if (!mounted) return;
      await _start(
        VideoPlayerController.networkUrl(Uri.parse(url)),
        onFullyLoaded: () => unawaited(cache.store(path)),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = userFacingError(e,
            fallback: 'Não foi possível carregar o vídeo. Tenta outra vez.'));
      }
    }
  }

  /// [onFullyLoaded] corre uma vez, quando o vídeo já chegou todo. Só aí
  /// se guarda o ficheiro: descarregá-lo ao mesmo tempo que se está a
  /// ver era disputar a rede com a própria reprodução.
  Future<void> _start(
    VideoPlayerController controller, {
    VoidCallback? onFullyLoaded,
  }) async {
    try {
      await controller.initialize();
    } catch (_) {
      unawaited(controller.dispose());
      rethrow;
    }
    if (!mounted) {
      unawaited(controller.dispose());
      return;
    }

    if (onFullyLoaded != null) {
      late final VoidCallback listener;
      listener = () {
        if (!isFullyLoaded(controller.value)) return;
        controller.removeListener(listener);
        onFullyLoaded();
      };
      controller.addListener(listener);
    }
    setState(() => _controller = controller);
    unawaited(controller.play());
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(title: Text(widget.exercise.name)),
      body: Center(
        child: _error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              )
            : controller == null
                ? const CircularProgressIndicator()
                : AspectRatio(
                    aspectRatio: controller.value.aspectRatio,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        VideoPlayer(controller),
                        // Uma imagem parada sem explicação parece a app
                        // bloqueada; a rodar, percebe-se que é a rede.
                        ValueListenableBuilder(
                          valueListenable: controller,
                          builder: (context, value, _) => value.isBuffering
                              ? const CircularProgressIndicator()
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
      ),
      floatingActionButton: controller == null
          ? null
          // Ouve o leitor: no fim do vídeo o botão ficava em "pausa".
          : ValueListenableBuilder(
              valueListenable: controller,
              builder: (context, value, _) => FloatingActionButton(
                onPressed: value.isPlaying ? controller.pause : controller.play,
                child: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
              ),
            ),
    );
  }
}

/// O vídeo já foi todo recebido — ou já se viu até ao fim, que dá no
/// mesmo (nem todas as plataformas contam o que têm em memória).
@visibleForTesting
bool isFullyLoaded(VideoPlayerValue value) {
  if (!value.isInitialized || value.duration == Duration.zero) return false;
  if (value.isCompleted) return true;
  // As margens vêm arredondadas; meio segundo não muda a resposta.
  const margin = Duration(milliseconds: 500);
  return value.buffered.any(
      (range) => range.start <= margin && range.end >= value.duration - margin);
}
