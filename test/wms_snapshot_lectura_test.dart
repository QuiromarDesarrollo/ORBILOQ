import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:orbiloq_wms/core/inventario_entorno.dart';
import 'package:orbiloq_wms/core/result.dart';
import 'package:orbiloq_wms/data/supabase_wms_repository.dart';
import 'package:orbiloq_wms/domain/models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef _Respuesta = FutureOr<http.Response> Function(http.Request);

const _rpc = 'wms_snapshot_lectura';
const _fuentes = {
  'vista_kardex': 'kardex',
  'vista_stock_ubicacion_detalle': 'stock',
  'vista_lote_items_detalle': 'lote_items',
  'reservas_despacho': 'reservas',
};

http.Response _json(http.Request request, Object? value, {int status = 200}) =>
    http.Response(
      jsonEncode(value),
      status,
      request: request,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, Object?> _datos({int filas = 0, int producido = 90}) => {
  'version': 1,
  'kardex': [
    for (var i = 0; i < filas; i++)
      {
        'item_orden_id': 'item-$i',
        'numero_op': 'OP-$i',
        'cliente': 'CLIENTE SINTÉTICO',
        'oc': 'OC-$i',
        'codigo': 'COD-$i',
        'descripcion': 'PRENDA DE PRUEBA',
        'talla': 'M',
        'cantidad_pedida': 100,
        'producido': producido,
        'recibido': 80,
        'despachado': 10,
        'fecha_ultima_entrega': '2026-11-30T10:00:00Z',
        'fecha_ultima_recepcion': '2026-11-30T11:00:00Z',
        'fecha_ultimo_despacho': '2026-11-30T12:00:00Z',
        'fecha_esperada_produccion': '2026-11-29T05:00:00Z',
        'fecha_esperada_logistica': '2026-12-01T05:00:00Z',
        'pendiente_reproceso': 2,
        'pendiente_aliados': 3,
        'admin_eliminado_en': i == 1 ? '2026-11-30T13:00:00Z' : null,
      },
  ],
  'stock': [
    for (var i = 0; i < filas; i++)
      {'item_orden_id': 'item-$i', 'ubicacion_codigo': 'A', 'cantidad': 70},
  ],
  'lote_items': [
    for (var i = 0; i < filas; i++)
      {
        'lote_numero': 'LOTE-$i',
        'operario_nombre': 'OPERARIO SINTÉTICO',
        'fecha_envio': '2026-11-30T10:00:00Z',
        'lote_item_id': 'linea-$i',
        'item_orden_id': 'item-$i',
        'op_numero': 'OP-$i',
        'item_cliente': 'CLIENTE SINTÉTICO',
        'item_oc': 'OC-$i',
        'item_codigo': 'COD-$i',
        'item_descripcion': 'PRENDA DE PRUEBA',
        'item_talla': 'M',
        'cantidad_pedida': 100,
        'cantidad_enviada': 80,
        'estado': 'recibido_conforme',
        'cantidad_recibida': 80,
        'ubicacion_destino_codigo': 'A',
        'fecha_recepcion': '2026-11-30T11:00:00Z',
      },
  ],
  'reservas': [
    for (var i = 0; i < filas; i++)
      {
        'item_id': 'item-$i',
        'cantidad': 5,
        'ubicacion': {'codigo': 'A'},
      },
  ],
};

class _Transporte {
  _Transporte() {
    client = SupabaseClient(
      'http://127.0.0.1:1',
      'clave-sintetica',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        peticiones.add(request);
        if (request.url.path.endsWith('/rpc/inventario_saldos_items')) {
          return _json(request, []);
        }
        return responder(request);
      }),
    );
    repo = SupabaseWmsRepository(client);
    subscription = repo.watch().listen(snapshots.add, onError: errores.add);
    addTearDown(() async {
      await subscription.cancel();
      repo.dispose();
      await client.dispose();
    });
  }

  late final SupabaseClient client;
  late final SupabaseWmsRepository repo;
  late final StreamSubscription<WmsSnapshot> subscription;
  final peticiones = <http.Request>[];
  final snapshots = <WmsSnapshot>[];
  final errores = <Object>[];
  _Respuesta responder = (r) => _json(r, _datos());

  Iterable<http.Request> get rpc =>
      peticiones.where((r) => r.url.path.endsWith('/rpc/$_rpc'));
  Iterable<http.Request> get rest =>
      peticiones.where((r) => _fuentes.containsKey(r.url.pathSegments.last));
  Future<WmsSnapshot> iniciar() => repo.cargarSnapshot();
}

Future<void> _eventos() => Future<void>.delayed(Duration.zero);

void main() {
  test(
    'RPC conserva más de 1000 filas por fuente sin REST ni truncamiento',
    () async {
      final t = _Transporte();
      t.responder = (r) => _json(r, _datos(filas: 1103));
      final snapshot = await t.iniciar();
      expect(t.rpc.length, 1);
      expect(t.rest, isEmpty);
      expect(t.peticiones.length, inventarioEnPruebas ? 2 : 1);
      expect(snapshot.kardex.length, 1103);
      expect(snapshot.kardex.map((k) => k.id).toSet().length, 1103);
      expect(snapshot.kardex.last.id, 'item-1102');
      expect(snapshot.kardex.last.ubicaciones, {'A': 70});
      expect(snapshot.kardex.last.reservas, {'A': 5});
      expect(snapshot.kardex.last.disponibleParaDespacho, 65);
      expect(
        snapshot.kardex.first.fechaDespacho!.toUtc(),
        DateTime.utc(2026, 11, 30, 12),
      );
      expect(
        snapshot.kardex.first.fechaEsperadaProduccion!.toUtc(),
        DateTime.utc(2026, 11, 29, 5),
      );
      expect(snapshot.kardex.first.pendienteReproceso, 2);
      expect(snapshot.kardex.first.pendienteAliados, 3);
      expect(snapshot.kardex[1].eliminada, isTrue);
      expect(snapshot.lotes.length, 1103);
      expect(snapshot.lotes.last.id, 'LOTE-1102');
      expect(snapshot.lotes.last.lineas.single.item.id, 'item-1102');
      expect(snapshot.lotes.last.lineas.single.cantidadRecibida, 80);
      expect(t.errores, isEmpty);
    },
  );

  final invalidos = <String, Object?>{
    'respuesta no objeto': [],
    'versión incompatible': {..._datos(), 'version': 2},
    'fuente ausente': {..._datos()}..remove('reservas'),
    'fuente de tipo incorrecto': {..._datos(), 'stock': {}},
    'fila de tipo incorrecto': {
      ..._datos(),
      'kardex': [null],
    },
  };
  for (final caso in invalidos.entries) {
    test(
      'Payload ${caso.key} propaga error y permite reintentar sin REST',
      () async {
        final t = _Transporte();
        await t.iniciar();
        await _eventos();
        final antes = t.snapshots.length;
        t.responder = (r) => _json(r, caso.value);
        final error =
            caso.key == 'fila de tipo incorrecto'
                ? isA<TypeError>()
                : isA<StateError>();
        await expectLater(t.repo.refrescar(), throwsA(error));
        await _eventos();
        expect(t.snapshots.length, antes);
        expect(t.errores.single, error);
        expect(t.rest, isEmpty);
        t.responder = (r) => _json(r, _datos(filas: 1, producido: 91));
        await t.repo.refrescar();
        await _eventos();
        expect(t.rpc.length, 3);
        expect(t.snapshots.last.kardex.single.producido, 91);
        expect(t.rest, isEmpty);
      },
    );
  }

  for (final fallo in ['42501', '57014', 'timeout de transporte']) {
    test('$fallo no activa fallback y el reintento consulta el RPC', () async {
      final t = _Transporte();
      await t.iniciar();
      t.responder = (r) {
        if (fallo == 'timeout de transporte') {
          throw TimeoutException('Tiempo de lectura agotado sintético');
        }
        return _json(r, {
          'code': fallo,
          'message':
              fallo == '42501'
                  ? 'permission denied for function public.wms_snapshot_lectura()'
                  : 'canceling statement due to statement timeout',
        }, status: fallo == '42501' ? 403 : 400);
      };
      await expectLater(
        t.repo.refrescar(),
        throwsA(
          fallo == 'timeout de transporte'
              ? isA<TimeoutException>()
              : isA<PostgrestException>().having(
                (e) => e.code,
                'código',
                fallo,
              ),
        ),
      );
      expect(t.rest, isEmpty);
      t.responder = (r) => _json(r, _datos(filas: 1, producido: 92));
      await t.repo.refrescar();
      await _eventos();
      expect(t.rpc.length, 3);
      expect(t.snapshots.last.kardex.single.producido, 92);
      expect(t.rest, isEmpty);
    });
  }

  for (final codigo in ['PGRST202', '42883']) {
    test(
      'Ausencia exacta $codigo usa REST completo aunque cada página devuelva solo 500',
      () async {
        final t = _Transporte();
        var datos = _datos(filas: 1103);
        t.responder = (r) {
          if (r.url.path.endsWith('/rpc/$_rpc')) {
            return _json(r, {
              'code': codigo,
              'message':
                  codigo == 'PGRST202'
                      ? 'Could not find the function public.wms_snapshot_lectura without parameters in the schema cache'
                      : 'function public.wms_snapshot_lectura() does not exist',
            }, status: 404);
          }
          final fuente = _fuentes[r.url.pathSegments.last];
          if (fuente == null) {
            return _json(r, {'message': 'Ruta inesperada'}, status: 400);
          }
          expect(r.url.queryParameters['limit'], '1000');
          final offset = int.parse(r.url.queryParameters['offset']!);
          return _json(
            r,
            (datos[fuente] as List).skip(offset).take(500).toList(),
          );
        };
        final snapshot = await t.iniciar();
        expect(snapshot.kardex.length, 1103);
        expect(snapshot.kardex.map((k) => k.id).toSet().length, 1103);
        expect(snapshot.kardex.last.id, 'item-1102');
        expect(snapshot.kardex.last.ubicaciones, {'A': 70});
        expect(snapshot.kardex.last.reservas, {'A': 5});
        expect(snapshot.lotes.length, 1103);
        for (final fuente in _fuentes.keys) {
          expect(
            t.rest
                .where((r) => r.url.pathSegments.last == fuente)
                .map((r) => r.url.queryParameters['offset'])
                .toList(),
            ['0', '500', '1000', '1103'],
          );
        }
        expect(t.rpc.length, 1);
        datos = _datos(filas: 1103, producido: 93);
        await t.repo.refrescar();
        await _eventos();
        expect(t.snapshots.last.kardex.last.producido, 93);
        expect(
          t.rpc.length,
          1,
          reason: 'La compatibilidad se recuerda sin retener filas',
        );
        expect(t.rest.length, 32);
        expect(t.errores, isEmpty);
      },
    );
  }

  for (final nombre in [
    'public.wms_snapshot_lectura_interna()',
    'otra_schema.wms_snapshot_lectura()',
    'public.wms_snapshot_lectura(integer)',
  ]) {
    test(
      '42883 de $nombre se propaga y no oculta el defecto con REST',
      () async {
        final t = _Transporte();
        await t.iniciar();
        t.responder =
            (r) => _json(r, {
              'code': '42883',
              'message': 'function $nombre does not exist',
            }, status: 400);
        await expectLater(
          t.repo.refrescar(),
          throwsA(
            isA<PostgrestException>().having(
              (e) => e.message,
              'mensaje',
              contains(nombre),
            ),
          ),
        );
        expect(t.rest, isEmpty);
        t.responder = (r) => _json(r, _datos());
        await t.repo.refrescar();
        expect(t.rpc.length, 3);
        expect(t.rest, isEmpty);
      },
    );
  }

  test(
    'Guardar durante una lectura RPC espera datos nuevos posteriores al guardado',
    () async {
      final t = _Transporte();
      t.responder = (r) => _json(r, _datos(filas: 1, producido: 10));
      await t.iniciar();
      final viejaIniciada = Completer<void>();
      final liberarVieja = Completer<void>();
      final nuevaIniciada = Completer<void>();
      final liberarNueva = Completer<void>();
      final guardadoConfirmado = Completer<void>();
      var lecturas = 0;
      addTearDown(() {
        if (!liberarVieja.isCompleted) liberarVieja.complete();
        if (!liberarNueva.isCompleted) liberarNueva.complete();
      });
      t.responder = (r) async {
        if (r.url.path.endsWith('/rpc/admin_eliminar_linea')) {
          guardadoConfirmado.complete();
          return _json(r, null);
        }
        lecturas++;
        if (lecturas == 1) {
          viejaIniciada.complete();
          await liberarVieja.future;
          return _json(r, _datos(filas: 1, producido: 20));
        }
        nuevaIniciada.complete();
        await liberarNueva.future;
        return _json(r, _datos(filas: 1, producido: 30));
      };
      final lecturaVieja = t.repo.refrescar();
      await viejaIniciada.future;
      var terminado = false;
      final guardado = t.repo
          .eliminarLineaAdmin('item-0', 'versión', 'SINTÉTICO')
          .then((result) {
            terminado = true;
            return result;
          });
      await guardadoConfirmado.future;
      await _eventos();
      expect(terminado, isFalse);
      expect(lecturas, 1);
      liberarVieja.complete();
      await lecturaVieja;
      await nuevaIniciada.future;
      expect(
        terminado,
        isFalse,
        reason: 'La lectura anterior al guardado no satisface su refresco',
      );
      liberarNueva.complete();
      expect(await guardado, isA<Ok<void>>());
      await _eventos();
      expect(t.snapshots.last.kardex.single.producido, 30);
      expect(t.rpc.length, 3);
      expect(
        t.peticiones
            .where((r) => r.url.path.endsWith('/rpc/admin_eliminar_linea'))
            .length,
        1,
      );
      expect(t.rest, isEmpty);
      expect(t.errores, isEmpty);
    },
  );
}
