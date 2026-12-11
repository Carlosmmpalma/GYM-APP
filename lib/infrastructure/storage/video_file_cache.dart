import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Os vídeos de exercício já vistos, guardados no telemóvel.
///
/// O `Cache-Control` que se põe no upload só serve a web: os leitores de
/// vídeo do iOS e do Android não guardam nada entre aberturas. Rever a
/// execução antes da 2.ª série descarregava o ficheiro inteiro outra
/// vez, tal como na semana seguinte, e na outra — pela rede do ginásio,
/// que é onde isto se usa.
///
/// Vive na pasta de cache do sistema, que o sistema pode esvaziar quando
/// precisar de espaço. Nada aqui pode falhar para fora: sem cache, o
/// vídeo continua a ver-se pela rede, como antes.
class VideoFileCache {
  VideoFileCache({
    required this.download,
    required this.contentTypeOf,
    Future<Directory> Function()? directory,
    this.maxBytes = 300 * 1024 * 1024,
    this.maxAge = const Duration(days: 30),
  }) : _baseDirectory = directory ?? getApplicationCacheDirectory;

  /// Descarrega o ficheiro em `path` (no Storage) para o disco.
  final Future<void> Function(String path, String localPath) download;
  final Future<String?> Function(String path) contentTypeOf;
  final Future<Directory> Function() _baseDirectory;

  final int maxBytes;

  /// O mesmo prazo do `Cache-Control`. Um vídeo novo tem um caminho novo
  /// (ver `uploadExerciseVideo`), por isso isto só interessa aos
  /// carregados por versões antigas da app, que reescreviam o mesmo.
  final Duration maxAge;

  final _inProgress = <String>{};

  /// A extensão não é cosmética: o leitor do iOS decide o formato de um
  /// ficheiro LOCAL por ela, e sem extensão recusa-o.
  static const _extensions = {
    'video/mp4': 'mp4',
    'video/quicktime': 'mov',
    'video/webm': 'webm',
    'video/x-msvideo': 'avi',
    'video/x-matroska': 'mkv',
  };

  static String _keyFor(String path) =>
      path.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');

  Future<Directory> _directory() async {
    final base = await _baseDirectory();
    final directory = Directory('${base.path}/exercise_videos');
    return directory.create(recursive: true);
  }

  /// O ficheiro local, ou `null` se for preciso ir à rede.
  Future<File?> lookup(String path) async {
    if (kIsWeb) return null;
    try {
      final directory = await _directory();
      for (final extension in _extensions.values) {
        final file = File('${directory.path}/${_keyFor(path)}.$extension');
        if (!await file.exists()) continue;
        final age = DateTime.now().difference(await file.lastModified());
        if (age <= maxAge) return file;
        await file.delete();
      }
    } catch (error) {
      debugPrint('Cache de vídeos indisponível: $error');
    }
    return null;
  }

  /// Guarda o vídeo para a próxima vez.
  Future<void> store(String path) async {
    if (kIsWeb || !_inProgress.add(path)) return;
    try {
      if (await lookup(path) != null) return;
      final extension = _extensions[await contentTypeOf(path)];
      if (extension == null) return;

      final directory = await _directory();
      // Para um nome provisório primeiro: um download interrompido não
      // pode ficar com cara de vídeo completo.
      final partial = File('${directory.path}/${_keyFor(path)}.part');
      await download(path, partial.path);
      await partial.rename('${directory.path}/${_keyFor(path)}.$extension');
      await _trim(directory);
    } catch (error) {
      debugPrint('Não foi possível guardar o vídeo: $error');
    } finally {
      _inProgress.remove(path);
    }
  }

  Future<void> evict(String path) async {
    if (kIsWeb) return;
    try {
      final directory = await _directory();
      for (final extension in _extensions.values) {
        final file = File('${directory.path}/${_keyFor(path)}.$extension');
        if (await file.exists()) await file.delete();
      }
    } catch (error) {
      debugPrint('Não foi possível apagar o vídeo guardado: $error');
    }
  }

  /// Passado o teto, saem os mais antigos.
  Future<void> _trim(Directory directory) async {
    final files = <({File file, int size, DateTime modified})>[];
    await for (final entity in directory.list()) {
      if (entity is! File || entity.path.endsWith('.part')) continue;
      final stat = await entity.stat();
      files.add((file: entity, size: stat.size, modified: stat.modified));
    }
    files.sort((a, b) => a.modified.compareTo(b.modified));

    var total = files.fold(0, (sum, entry) => sum + entry.size);
    for (final entry in files) {
      if (total <= maxBytes) return;
      await entry.file.delete();
      total -= entry.size;
    }
  }
}
