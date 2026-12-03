import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbiloq_wms/core/theme/app_theme.dart';
import 'package:orbiloq_wms/features/masiva/masiva_documentos.dart';
import 'package:orbiloq_wms/features/masiva/presentation/masiva_selector_pdf.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font =
        FontLoader('Roboto')
          ..addFont(rootBundle.load('assets/fonts/LiberationSans-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/LiberationSans-Bold.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  for (final size in [
    const Size(320, 568),
    const Size(768, 390),
    const Size(1440, 900),
  ]) {
    testWidgets('Descargas y cancelación a ${size.width} × ${size.height}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final resultados = <VistaPdfMasiva?>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed:
                        () async => resultados.add(
                          await seleccionarVistaPdfMasiva(
                            context,
                            esLista: true,
                          ),
                        ),
                    child: const Text('Generar lista'),
                  ),
                ),
          ),
        ),
      );
      for (final etiqueta in [
        'Descargar lista parcial',
        'Descargar solo kits nuevos',
        'Descargar pendiente',
        'Cancelar',
        'Escape',
      ]) {
        await tester.tap(find.text('Generar lista'));
        await tester.pumpAndSettle();
        expect(find.text('Opciones de descarga'), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (etiqueta == 'Escape') {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          await tester.ensureVisible(find.text(etiqueta));
          await tester.pumpAndSettle();
          await tester.tap(find.text(etiqueta));
        }
        await tester.pumpAndSettle();
        expect(find.text('Opciones de descarga'), findsNothing);
        expect(tester.takeException(), isNull);
      }
      expect(resultados, [
        VistaPdfMasiva.completos,
        VistaPdfMasiva.nuevos,
        VistaPdfMasiva.pendientes,
        null,
        null,
      ]);
    });
  }
}
