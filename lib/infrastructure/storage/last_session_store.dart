import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../domain/entities/app_user.dart';
import '../../domain/entities/role.dart';

/// Quem estava a usar a app da última vez.
///
/// O papel de cada pessoa vem no token do Firebase, e o token dura uma
/// hora. Abrir a app no dia seguinte é sempre com ele expirado: a app
/// tinha de ir buscar outro antes de mostrar fosse o que fosse, e sem
/// rede não mostrava nada — com os dados todos no telemóvel.
///
/// Isto só serve para escolher que ecrãs desenhar enquanto o token não
/// chega. **Não dá acesso a nada**: quem autoriza cada leitura e cada
/// escrita continua a ser o servidor, com o token verdadeiro. Por isso um
/// ficheiro simples chega, sem nada de secreto lá dentro.
///
/// Nada aqui pode falhar para fora — sem ficheiro, espera-se pelo token
/// como sempre.
class LastSessionStore {
  LastSessionStore({Future<Directory> Function()? directory})
      : _baseDirectory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _baseDirectory;

  Future<File> _file() async =>
      File('${(await _baseDirectory()).path}/last_session.json');

  /// A última sessão guardada, se for de [uid].
  Future<AppUser?> read(String uid) async {
    if (kIsWeb) return null;
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      final data = jsonDecode(await file.readAsString()) as Map;
      if (data['uid'] != uid) return null;
      final roles = (data['roles'] as List)
          .map((role) => Role.fromClaim(role as String))
          .toSet();
      if (roles.isEmpty) return null;
      return AppUser(
        uid: uid,
        tenantId: data['tenantId'] as String,
        roles: roles,
      );
    } catch (error) {
      debugPrint('Última sessão ilegível: $error');
      return null;
    }
  }

  Future<void> write(AppUser user) async {
    if (kIsWeb) return;
    try {
      await (await _file()).writeAsString(jsonEncode({
        'uid': user.uid,
        'tenantId': user.tenantId,
        'roles': [for (final role in user.roles) role.name],
      }));
    } catch (error) {
      debugPrint('Última sessão não ficou guardada: $error');
    }
  }

  Future<void> clear() async {
    if (kIsWeb) return;
    try {
      final file = await _file();
      if (await file.exists()) await file.delete();
    } catch (error) {
      debugPrint('Última sessão não foi apagada: $error');
    }
  }
}
