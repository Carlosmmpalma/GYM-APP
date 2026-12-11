import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:gym_saas/core/theme/app_theme.dart';

/// O `bootstrap` proíbe o `google_fonts` de ir à internet. Se o tema
/// passar a usar uma variante que não está em `assets/fonts/`, o texto
/// aparece com a letra do sistema e mais nada avisa — avisa isto.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('todas as letras do tema vêm dentro da app', () async {
    GoogleFonts.config.allowRuntimeFetching = false;

    AppTheme.dark;
    AppTheme.display(fontSize: 18);

    // Rebenta se alguma não estiver nos assets.
    await GoogleFonts.pendingFonts();
  });

  test('os nomes são os que o google_fonts procura', () async {
    for (final name in ['Inter-Regular.ttf', 'Oswald-SemiBold.ttf']) {
      final bundled = await rootBundle.load('assets/fonts/$name');
      expect(
        bundled.lengthInBytes,
        File('assets/fonts/$name').lengthSync(),
      );
    }
  });
}
