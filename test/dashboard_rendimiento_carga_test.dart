import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbiloq_wms/application/dashboard_acceso.dart';
import 'package:orbiloq_wms/application/providers.dart';
import 'package:orbiloq_wms/data/reportes_admin_repository.dart';
import 'package:orbiloq_wms/domain/sesion.dart';
import 'package:orbiloq_wms/features/admin/presentation/dashboard_ejecutivo_page.dart';

class _ReportesPendientes extends Fake implements ReportesAdminRepository {
  final corte = Completer<FilaReporte>();
  final movimientos = Completer<List<FilaReporte>>();
  final solicitudes = <String>[];

  @override
  Future<FilaReporte> resumen() {
    solicitudes.add('resumen');
    return corte.future;
  }

  @override
  Future<List<FilaReporte>> cargar(String tipo) {
    solicitudes.add(tipo);
    return movimientos.future;
  }
}

void main() {
  test(
    'El dashboard inicia corte y movimientos sin sumar esperas de red',
    () async {
      final repo = _ReportesPendientes();
      final container = ProviderContainer(
        overrides: [
          dashboardAccesoProvider.overrideWithValue((
            'prueba',
            RolCuenta.admin,
          )),
          reportesAdminProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      final carga = container.read(dashboardEjecutivoProvider.future);
      await Future<void>.delayed(Duration.zero);
      final iniciadasSinEsperar = List<String>.of(repo.solicitudes);
      repo.corte.complete({'actualizado_en': '2026-11-30T19:00:00Z'});
      repo.movimientos.complete([
        {'registro': 'PRUEBA', 'cantidad': 37},
      ]);
      final resultado = await carga;
      expect(iniciadasSinEsperar, ['resumen', 'movimientos']);
      expect(resultado.corte, DateTime.utc(2026, 11, 30, 19));
      expect(resultado.movimientos.single['cantidad'], 37);
    },
  );

  test('Sin acceso al dashboard no inicia ninguna consulta', () async {
    final repo = _ReportesPendientes();
    final container = ProviderContainer(
      overrides: [
        dashboardAccesoProvider.overrideWithValue((
          'prueba',
          RolCuenta.logistica,
        )),
        reportesAdminProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    await expectLater(
      container.read(dashboardEjecutivoProvider.future),
      throwsStateError,
    );
    expect(repo.solicitudes, isEmpty);
  });
}
