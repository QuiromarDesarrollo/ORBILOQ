import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbiloq_wms/application/providers.dart';
import 'package:orbiloq_wms/application/auth_providers.dart';
import 'package:orbiloq_wms/data/destinatarios_empaque.dart';
import 'package:orbiloq_wms/data/empaques_repository.dart';
import 'package:orbiloq_wms/data/seguimiento_entregas.dart';
import 'package:orbiloq_wms/domain/models.dart';
import 'package:orbiloq_wms/domain/wms_repository.dart';
import 'package:orbiloq_wms/features/despacho/presentation/seguimiento_entregas_tabla.dart';
import 'package:orbiloq_wms/features/despacho/presentation/despacho_dialog.dart';
import 'package:orbiloq_wms/features/recepcion/presentation/recepcion_dialog.dart';

class CargasRecepcion implements WmsRepository {
  final movimientos = Completer<List<Movimiento>>();
  int consultasMovimientos = 0;
  @override
  Future<List<Movimiento>> cargarRecepciones() {
    consultasMovimientos++;
    return movimientos.future;
  }

  @override
  Future<List<String>> cargarUbicaciones() async => ['A'];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class CargasDespacho extends CargasRecepcion {
  final actualizado = Completer<void>();
  int refrescos = 0;
  @override
  Future<void> refrescar() {
    refrescos++;
    return actualizado.future;
  }
}

void main() {
  for (final (width, escala) in [
    (320.0, 1.0),
    (360.0, 1.0),
    (390.0, 1.3),
    (1440.0, 1.0),
  ]) {
    testWidgets(
      'Sincronizar Despacho $width texto $escala inicia stock y catalogos en paralelo',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repo = CargasDespacho();
        final destinos = Completer<List<Map<String, dynamic>>>();
        final empaques = Completer<List<Map<String, dynamic>>>();
        var consultasDestinos = 0, consultasEmpaques = 0;
        var bloqueados = false;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              wmsRepositoryProvider.overrideWithValue(repo),
              usuarioSesionProvider.overrideWith((ref) async => null),
              wmsSnapshotProvider.overrideWith(
                (ref) => Stream.value(WmsSnapshot(kardex: [], lotes: [])),
              ),
              destinatariosEmpaqueProvider.overrideWith((ref) async {
                consultasDestinos++;
                return bloqueados ? destinos.future : [];
              }),
              empaquesProvider.overrideWith((ref) async {
                consultasEmpaques++;
                return bloqueados ? empaques.future : [];
              }),
            ],
            child: MaterialApp(
              builder:
                  (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(escala)),
                    child: child!,
                  ),
              home: const Scaffold(body: DespachoDialog()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final antesD = consultasDestinos, antesE = consultasEmpaques;
        bloqueados = true;
        await tester.tap(
          find.byKey(const ValueKey('despacho-sincronizar-datos')),
        );
        await tester.pump();
        expect(repo.refrescos, 1);
        expect(consultasDestinos, antesD + 1);
        expect(consultasEmpaques, antesE + 1);
        expect(repo.actualizado.isCompleted, isFalse);
        destinos.complete([]);
        empaques.complete([]);
        await tester.pump();
        expect(find.text('Sincronizando…'), findsOneWidget);
        repo.actualizado.complete();
        await tester.pumpAndSettle();
        expect(find.text('Datos actualizados'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets(
    'Historial de Bodega inicia movimientos sin esperar al snapshot',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = CargasRecepcion();
      final snapshot = StreamController<WmsSnapshot>();
      addTearDown(snapshot.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            wmsRepositoryProvider.overrideWithValue(repo),
            wmsSnapshotProvider.overrideWith((ref) => snapshot.stream),
          ],
          child: const MaterialApp(home: Scaffold(body: RecepcionDialog())),
        ),
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(Tab, 'Historial'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(
        repo.consultasMovimientos,
        1,
        reason: 'La red independiente ya trabaja mientras llega el snapshot',
      );
      repo.movimientos.complete([]);
      await tester.pump();
      snapshot.add(WmsSnapshot(kardex: [], lotes: []));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets(
      'Despacho $width no descarga Liberados oculto y conserva filtro al alternar',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var consultas = 0;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              entregasProvider.overrideWith((ref) async {
                consultas++;
                return [];
              }),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: SeguimientoPanel(pendientes: Text('PENDIENTES')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(consultas, 0);
        expect(find.text('PENDIENTES'), findsOneWidget);
        await tester.tap(find.text('Liberados'));
        await tester.pumpAndSettle();
        expect(consultas, 1);
        final search = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.labelText == 'Buscar LE o cliente',
        );
        await tester.enterText(search, 'CLIENTE PRUEBA');
        await tester.pump();
        await tester.tap(find.text('Por liberar'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Liberados'));
        await tester.pumpAndSettle();
        expect(consultas, 1);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText).first)
              .controller
              .text,
          'CLIENTE PRUEBA',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
