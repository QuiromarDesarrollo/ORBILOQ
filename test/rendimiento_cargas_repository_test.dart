import 'dart:async';
import 'dart:convert';
import 'dart:collection';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:orbiloq_wms/core/inventario_entorno.dart';
import 'package:orbiloq_wms/data/inventario_repository.dart';
import 'package:orbiloq_wms/data/despachos_oc_repository.dart';
import 'package:orbiloq_wms/data/lecturas_en_curso.dart';
import 'package:orbiloq_wms/data/reportes_admin_repository.dart';
import 'package:orbiloq_wms/data/supabase_wms_repository.dart';
import 'package:orbiloq_wms/domain/models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ItemsMedidos extends ListBase<ItemKardex> {
  ItemsMedidos(this.filas);
  final List<ItemKardex> filas;
  int lecturas = 0;
  @override
  int get length => filas.length;
  @override
  set length(int _) => throw UnsupportedError('Solo lectura');
  @override
  ItemKardex operator [](int index) {
    lecturas++;
    return filas[index];
  }

  @override
  void operator []=(int index, ItemKardex value) =>
      throw UnsupportedError('Solo lectura');
}

void main() {
  test(
    'Planificar 200 prendas recorre una vez el kardex y conserva stock/plan',
    () {
      final items = ItemsMedidos(
        List.generate(
          5000,
          (i) => ItemKardex(
            item: ItemOrden(
              id: 'i$i',
              op: '$i',
              cliente: 'PRUEBA',
              oc: 'OC',
              codigo: 'C$i',
              descripcion: 'PRENDA',
              talla: 'M',
              cantidadPedida: 10,
            ),
            producido: 10,
            recibido: 10,
            despachado: 0,
            ubicaciones: const {'A': 10},
          ),
        ),
      );
      final cantidades = {for (var i = 4800; i < 5000; i++) 'i$i': 1};
      for (final id in cantidades.keys) {
        expect(items.where((i) => i.id == id && !i.eliminada).first.id, id);
      }
      final antes = items.lecturas;
      items.lecturas = 0;
      final plan = planificarDespacho(items, cantidades);
      expect(plan.length, 200);
      expect(
        plan.every((f) => f['cantidad'] == 1 && f['ubicacion'] == 'A'),
        isTrue,
      );
      expect(plan.map((f) => f['item_id']).toList(), cantidades.keys.toList());
      expect(items.lecturas, 5000);
      expect(antes, 980100);
    },
  );
  test(
    'Lecturas concurrentes comparten viaje; nueva sesión y reintento consultan de nuevo',
    () async {
      final lecturas = LecturasEnCurso();
      final respuestas = <Completer<int>>[];
      Future<int> leer(String sesion, {String clave = 'resumen'}) =>
          lecturas.leer<int>(
            clave: clave,
            sesion: sesion,
            consultar: () {
              final respuesta = Completer<int>();
              respuestas.add(respuesta);
              return respuesta.future;
            },
          );
      final primeras = List.generate(4, (_) => leer('sesion-A'));
      final otraSesion = leer('sesion-B');
      final otraClave = leer('sesion-A', clave: 'inventario');
      expect(respuestas.length, 3);
      respuestas[0].complete(10);
      respuestas[1].complete(20);
      respuestas[2].complete(30);
      expect(await Future.wait(primeras), [10, 10, 10, 10]);
      expect(await otraSesion, 20);
      expect(await otraClave, 30);
      final fallo = leer('sesion-A');
      final esperado = expectLater(fallo, throwsStateError);
      respuestas[3].completeError(StateError('Sin conexion'));
      await esperado;
      final reintento = leer('sesion-A');
      expect(respuestas.length, 5);
      respuestas[4].complete(40);
      expect(await reintento, 40);
    },
  );

  test(
    'Dashboard comparte un corte servidor y reportes repetidos sin retener resultados',
    () async {
      final liberarResumen = Completer<void>();
      var resumenes = 0;
      final paginas = <String, int>{};
      final cortes = <String>[];
      final client = SupabaseClient(
        'https://test.supabase.co',
        'test',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('admin_reporte_resumen')) {
            resumenes++;
            await liberarResumen.future;
            return http.Response(
              jsonEncode({
                'actualizado_en': '2026-11-30T20:00:00Z',
                'revision': resumenes,
              }),
              200,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          }
          final params = jsonDecode(request.body) as Map;
          final tipo = '${params['p_tipo']}';
          paginas[tipo] = (paginas[tipo] ?? 0) + 1;
          cortes.add('${params['p_corte']}');
          return http.Response(
            jsonEncode([
              {'registro': '1', 'fecha': '2026-11-30', 'op': 'ORIGINAL'},
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = SupabaseReportesAdminRepository(client);
      final resumen = repo.resumen();
      final movimientos = repo.cargar('movimientos');
      final auditoria = repo.cargar('auditoria');
      final nc = repo.cargar('no_conforme');
      final repetido = repo.cargar('movimientos');
      await Future<void>.delayed(Duration.zero);
      expect(
        resumenes,
        1,
        reason: 'Antes eran cuatro peticiones independientes del mismo corte',
      );
      liberarResumen.complete();
      await Future.wait([resumen, auditoria, nc]);
      final filas = await movimientos;
      final otras = await repetido;
      expect(paginas, {'movimientos': 1, 'auditoria': 1, 'no_conforme': 1});
      expect(cortes.toSet(), {'2026-11-30T20:00:00Z'});
      filas.first['op'] = 'CAMBIADO';
      expect(otras.first['op'], 'ORIGINAL');
      await repo.resumen();
      expect(
        resumenes,
        2,
        reason: 'Actualizar consulta el servidor; no hay TTL',
      );
      await repo.cargar('movimientos');
      expect(resumenes, 3);
      expect(paginas['movimientos'], 2);
    },
  );

  test(
    'Inventario comparte solo lecturas idénticas, nunca escrituras ni consultas posteriores',
    () async {
      final liberar = Completer<void>();
      var consultas = 0;
      final client = SupabaseClient(
        'https://test.supabase.co',
        'test',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          consultas++;
          await liberar.future;
          return http.Response(
            request.url.path.endsWith('inventario_listar')
                ? '{"filas":[],"total":0}'
                : 'null',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repo = InventarioRepository(client);
      final a = repo.listar('', 0),
          b = repo.listar('', 0),
          otra = repo.listar('OTRA', 0);
      final escritura = repo.ejecutar('inventario_guardar', {}),
          segunda = repo.ejecutar('inventario_guardar', {});
      await Future<void>.delayed(Duration.zero);
      expect(
        consultas,
        4,
        reason:
            'Una lectura repetida comparte solicitud; escrituras siguen independientes',
      );
      liberar.complete();
      await Future.wait([a, b, otra, escritura, segunda]);
      await repo.listar('', 0);
      expect(consultas, 5);
    },
  );

  for (final conRefrescoPosterior in [false, true]) {
    test(
      'Snapshot inicial evita otra carga, respetando barrera posterior=$conRefrescoPosterior',
      () async {
        final fuentes = inventarioEnPruebas ? 2 : 1;
        final inicio = List.generate(2, (_) => Completer<void>());
        final liberar = List.generate(2, (_) => Completer<void>());
        var consultas = 0;
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          if (!request.uri.path.startsWith('/rest/v1/')) {
            request.response.statusCode = 404;
            await request.response.close();
            return;
          }
          final ciclo = consultas ~/ fuentes;
          consultas++;
          if (consultas % fuentes == 0) inicio[ciclo].complete();
          await liberar[ciclo].future;
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            request.uri.path.endsWith('/rpc/wms_snapshot_lectura')
                ? '{"version":1,"kardex":[],"stock":[],"lote_items":[],"reservas":[]}'
                : '[]',
          );
          await request.response.close();
        });
        final client = SupabaseClient(
          'http://127.0.0.1:${server.port}',
          'test',
        );
        final repo = SupabaseWmsRepository(client);
        addTearDown(() async {
          for (final r in liberar) {
            if (!r.isCompleted) r.complete();
          }
          repo.dispose();
          await client.dispose();
          await server.close(force: true);
        });
        await inicio[0].future.timeout(const Duration(seconds: 5));
        final posterior = conRefrescoPosterior ? repo.refrescar() : null;
        var leido = false;
        final lectores = List.generate(
          4,
          (_) => repo.cargarSnapshot().then((r) {
            leido = true;
            return r;
          }),
        );
        expect(consultas, fuentes);
        liberar[0].complete();
        if (conRefrescoPosterior) {
          await inicio[1].future.timeout(const Duration(seconds: 5));
          expect(
            leido,
            isFalse,
            reason:
                'No acepta snapshot iniciado antes de la barrera de refresco',
          );
          liberar[1].complete();
          await posterior;
        }
        await Future.wait(lectores);
        expect(consultas, fuentes * (conRefrescoPosterior ? 2 : 1));
      },
    );
  }

  test(
    'Después de guardar inventario no se reutiliza la lectura anterior pendiente',
    () async {
      final vieja = Completer<http.Response>();
      var lecturas = 0;
      late http.Request primera;
      final client = SupabaseClient(
        'https://test.supabase.co',
        'test',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('inventario_listar')) {
            lecturas++;
            if (lecturas == 1) {
              primera = request;
              return vieja.future;
            }
            return http.Response(
              '{"filas":[],"total":2}',
              200,
              request: request,
            );
          }
          return http.Response('null', 200, request: request);
        }),
      );
      addTearDown(client.dispose);
      final repo = InventarioRepository(client);
      final lecturaVieja = repo.listar('', 0);
      await Future<void>.delayed(Duration.zero);
      await repo.ejecutar('inventario_guardar', {});
      final fresca = await repo.listar('', 0);
      expect(lecturas, 2);
      expect(fresca['total'], 2);
      vieja.complete(
        http.Response('{"filas":[],"total":0}', 200, request: primera),
      );
      expect((await lecturaVieja)['total'], 0);
      expect(fresca['total'], 2);
    },
  );
}
