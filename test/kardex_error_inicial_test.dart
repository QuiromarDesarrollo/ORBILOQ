import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbiloq_wms/application/auth_providers.dart';
import 'package:orbiloq_wms/application/providers.dart';
import 'package:orbiloq_wms/core/theme/app_theme.dart';
import 'package:orbiloq_wms/data/in_memory_wms_repository.dart';
import 'package:orbiloq_wms/domain/models.dart';
import 'package:orbiloq_wms/domain/wms_repository.dart';
import 'package:orbiloq_wms/features/kardex/presentation/kardex_page.dart';

class _LecturaRecuperable implements WmsRepository {
  final memoria = InMemoryWmsRepository.seeded();
  final eventos = StreamController<WmsSnapshot>.broadcast();
  int reintentos = 0;

  @override
  Stream<WmsSnapshot> watch() => eventos.stream;

  @override
  Future<void> refrescar() async {
    reintentos++;
    eventos.add(await memoria.cargarSnapshot());
  }

  @override
  void dispose() {
    eventos.close();
    memoria.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final size in [const Size(390, 844), const Size(1440, 900)]) {
    testWidgets('Error inicial permite reintentar en $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _LecturaRecuperable();
      addTearDown(repo.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            usarSupabaseProvider.overrideWithValue(false),
            usuarioSesionProvider.overrideWith((ref) async => null),
            wmsRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.kardex(TemaModo.corporativo),
            home: const KardexPage(),
          ),
        ),
      );
      await tester.pump();
      repo.eventos.addError(StateError('Servicio temporalmente no disponible'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Reintentar'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(KardexPage)),
      );
      expect(container.read(kardexProvider), isEmpty);
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(repo.reintentos, 1);
      expect(tester.takeException(), isNull);
      expect(find.text('Control de operaciones'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
      expect(container.read(kardexProvider), isNotEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
