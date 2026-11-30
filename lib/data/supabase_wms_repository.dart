import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/result.dart';
import '../core/inventario_entorno.dart';
import '../domain/models.dart';
import '../domain/edicion_admin.dart';
import '../domain/wms_repository.dart';

/// Implementación real contra Supabase. Las reglas de negocio (límites de
/// producción, validación de stock) viven en funciones RPC de Postgres
/// (`crear_lote`, `recibir_lote_item`, `despachar`), no aquí — así quedan
/// protegidas por transacciones del lado del servidor, sin condiciones de
/// carrera entre usuarios concurrentes.
class SupabaseWmsRepository implements WmsRepository {
  @override
  Future<List<Movimiento>> cargarRecepciones() async {
    final filas = await _traerTodo(
      (a, b) => _client
          .from('movimientos')
          .select('item_orden_id,cantidad,fecha,lote_id,lote_item_id,nota')
          .eq('tipo', 'recepcion')
          .order('id')
          .range(a, b),
    );
    return [
      for (final f in filas)
        Movimiento(
          tipo: TipoMovimiento.recepcion,
          itemId: f['item_orden_id'] as String,
          cantidad: (f['cantidad'] as num).toInt(),
          fecha: DateTime.parse(f['fecha'] as String),
          loteId: f['lote_id'] as String?,
          loteLineaId: f['lote_item_id'] as String?,
          nota: f['nota'] as String? ?? '',
        ),
    ];
  }

  @override
  Future<List<String>> cargarUbicaciones() async {
    final filas = await _traerTodo(
      (a, b) => _client
          .from('ubicaciones')
          .select('codigo')
          .eq('activa', true)
          .order('codigo')
          .range(a, b),
    );
    return [for (final f in filas) f['codigo'] as String];
  }

  @override
  Future<Result<void>> eliminarLineaAdmin(
    String itemId,
    String version,
    String motivo,
  ) async {
    try {
      await _client.rpc(
        'admin_eliminar_linea',
        params: {'p_item_id': itemId, 'p_version': version, 'p_motivo': motivo},
      );
      await _refrescarEnSegundoPlano();
      return const Ok(null);
    } on PostgrestException catch (e) {
      return Err(e.message);
    } catch (e) {
      return const Err(
        'No se pudo verificar la operacion. Actualiza antes de reintentar.',
      );
    }
  }

  @override
  Future<ContextoEdicionAdmin> cargarEdicionAdmin(String itemId) async {
    final data = await _client.rpc(
      'admin_contexto_edicion',
      params: {'p_item_id': itemId},
    );
    return ContextoEdicionAdmin.fromJson(
      Map<String, dynamic>.from(data as Map),
    );
  }

  @override
  Future<Result<Map<String, dynamic>>> editarAdmin(
    CambioAdmin cambio, {
    required bool confirmar,
  }) async {
    try {
      final data = await _client.rpc(
        cambio.recepciones.isEmpty
            ? 'admin_editar_kardex'
            : 'admin_editar_recepciones',
        params: cambio.parametros(confirmar),
      );
      if (confirmar) await _refrescarEnSegundoPlano();
      return Ok(Map<String, dynamic>.from(data as Map));
    } on PostgrestException catch (e) {
      return Err(e.message);
    } catch (e) {
      return Err(
        'No se pudo verificar la operación. Actualiza antes de reintentar: $e',
      );
    }
  }

  SupabaseWmsRepository(this._client) {
    final canal = _client
        .channel('wms_cambios')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'items_orden',
          callback: (_) => _programarRefresco(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'ordenes_produccion',
          callback: (_) => _programarRefresco(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'movimientos',
          callback: (_) => _programarRefresco(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'lotes',
          callback: (_) => _programarRefresco(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'lote_items',
          callback: (_) => _programarRefresco(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'reservas_despacho',
          callback: (_) => _programarRefresco(),
        );
    if (inventarioEnPruebas) {
      canal.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'inventario_actualizacion',
        callback: (_) => _programarRefresco(),
      );
    }
    _channel = canal.subscribe();
    _refrescarEnSegundoPlano();
  }

  final SupabaseClient _client;
  late final RealtimeChannel _channel;
  final StreamController<WmsSnapshot> _controller =
      StreamController.broadcast();
  WmsSnapshot? _ultimo;
  Timer? _avisoPendiente;
  Future<void>? _recarga;
  Completer<void>? _siguienteRecarga;
  bool _cerrado = false;
  bool _lecturaConjuntaNoDisponible = false;

  // Agrupa avisos por fila sin iniciar varias lecturas completas simultaneas.
  void _programarRefresco() {
    if (_cerrado || _avisoPendiente != null) return;
    _avisoPendiente = Timer(const Duration(milliseconds: 350), () {
      _avisoPendiente = null;
      _refrescarEnSegundoPlano();
    });
  }

  @override
  Future<WmsSnapshot> cargarSnapshot() async {
    // La consulta puntual que coincide con el arranque puede aprovechar esa
    // primera lectura. refrescar() sigue exigiendo otra lectura tras guardar.
    final inicial =
        _ultimo == null ? (_siguienteRecarga?.future ?? _recarga) : null;
    if (inicial != null) {
      await inicial;
    } else {
      await refrescar();
    }
    return _ultimo!;
  }

  @override
  Stream<WmsSnapshot> watch() async* {
    if (_ultimo != null) yield _ultimo!;
    yield* _controller.stream;
  }

  @override
  Future<void> refrescar() {
    if (_cerrado) return Future.value();
    _avisoPendiente?.cancel();
    _avisoPendiente = null;
    if (_recarga != null) {
      // Una solicitud posterior a un guardado necesita una lectura que comience
      // después de ella. Las solicitudes de este ciclo comparten esa lectura.
      return (_siguienteRecarga ??= Completer<void>()).future;
    }
    final completado = Completer<void>();
    _iniciarRecarga(completado);
    return completado.future;
  }

  void _iniciarRecarga(Completer<void> completado) {
    _recarga = completado.future;
    unawaited(_ejecutarRecarga(completado));
  }

  Future<void> _ejecutarRecarga(Completer<void> completado) async {
    try {
      final snapshot = await _cargarSnapshot();
      if (!_cerrado) {
        _ultimo = snapshot;
        _controller.add(snapshot);
      }
      // Termina esta solicitud aunque sigan llegando avisos de otros usuarios.
      completado.complete();
    } catch (e, stack) {
      if (!_cerrado) _controller.addError(e, stack);
      completado.completeError(e, stack);
    } finally {
      _recarga = null;
      final siguiente = _siguienteRecarga;
      _siguienteRecarga = null;
      if (siguiente != null) {
        if (_cerrado) {
          siguiente.complete();
        } else {
          _iniciarRecarga(siguiente);
        }
      }
    }
  }

  // Una operación ya guardada no debe parecer fallida por su recarga posterior.
  // El stream informa del fallo; el refresco manual sí propaga la excepción.
  Future<void> _refrescarEnSegundoPlano() async {
    try {
      await refrescar();
    } catch (_) {
      // Ya notificado por watch().
    }
  }

  @override
  void dispose() {
    _cerrado = true;
    _avisoPendiente?.cancel();
    _client.removeChannel(_channel);
    _controller.close();
  }

  // ---------------------------------------------------------------- lectura

  /// Supabase limita cada respuesta a un máximo de filas (por defecto 1000).
  /// Esta función pide "páginas" sucesivas hasta traer TODAS las filas —
  /// sin esto, tablas grandes se cortan en silencio.
  Future<List<Map<String, dynamic>>> _traerTodo(
    dynamic Function(int desde, int hasta) construirConsulta,
  ) async {
    const tamPagina = 1000;
    final todas = <Map<String, dynamic>>[];
    var desde = 0;
    while (true) {
      final resultado = await construirConsulta(desde, desde + tamPagina - 1);
      final lote = (resultado as List).cast<Map<String, dynamic>>();
      if (lote.isEmpty) break;
      todas.addAll(lote);
      // Avanza según lo que realmente llegó (no según lo pedido): si el
      // servidor entrega menos de tamPagina por su propio límite, esto
      // evita saltarse filas en la siguiente página.
      desde += lote.length;
    }
    return todas;
  }

  Future<List<Map<String, dynamic>>> _saldosInventario() async {
    if (!inventarioEnPruebas) return [];
    final filas = <Map<String, dynamic>>[];
    var despues = '';
    while (true) {
      final pagina =
          (await _client.rpc(
                    'inventario_saldos_items',
                    params: {'p_despues': despues},
                  )
                  as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
      filas.addAll(pagina);
      if (pagina.length < 500) return filas;
      final clave = '${pagina.last['clave']}';
      if (clave == despues) {
        throw StateError('No avanzó la consulta de inventario');
      }
      despues = clave;
    }
  }

  Future<List<List<Map<String, dynamic>>>> _datosOperativos() async {
    if (!_lecturaConjuntaNoDisponible) {
      try {
        final datos = await _client.rpc('wms_snapshot_lectura');
        if (datos is! Map || datos['version'] != 1) {
          throw StateError(
            'La lectura de operaciones devolvió un formato inválido.',
          );
        }
        final resultados = <List<Map<String, dynamic>>>[];
        for (final clave in ['kardex', 'stock', 'lote_items', 'reservas']) {
          final filas = datos[clave];
          if (filas is! List) {
            throw StateError('La lectura de operaciones no incluyó $clave.');
          }
          resultados.add([
            for (final fila in filas) Map<String, dynamic>.from(fila as Map),
          ]);
        }
        return resultados;
      } on PostgrestException catch (error) {
        // Compatibilidad durante el despliegue. Los fallos de permisos,
        // servidor o formato no deben repetir una carga costosa por otra vía.
        final faltaEsteRpc = RegExp(
          r'(?:^|[^\w.])(?:public\.)?wms_snapshot_lectura(?:\s*\(\s*\)|\s+without parameters\b)',
        ).hasMatch(error.message);
        if (!const {'PGRST202', '42883'}.contains(error.code) ||
            !faltaEsteRpc) {
          rethrow;
        }
        _lecturaConjuntaNoDisponible = true;
      }
    }
    return Future.wait([
      _traerTodo(
        (desde, hasta) => _client
            .from('vista_kardex')
            .select()
            .order('numero_op')
            .order('codigo')
            .range(desde, hasta),
      ),

      _traerTodo(
        (desde, hasta) => _client
            .from('vista_stock_ubicacion_detalle')
            .select()
            .range(desde, hasta),
      ),

      _traerTodo(
        (desde, hasta) => _client
            .from('vista_lote_items_detalle')
            .select()
            .order('fecha_envio', ascending: false)
            .range(desde, hasta),
      ),

      _traerTodo(
        (desde, hasta) => _client
            .from('reservas_despacho')
            .select('item_id,ubicacion:ubicaciones(codigo),cantidad')
            .order('despacho_id')
            .order('item_id')
            .order('ubicacion_id')
            .range(desde, hasta),
      ),
    ]);
  }

  Future<WmsSnapshot> _cargarSnapshot() async {
    // Cada vista se calcula una sola vez por lectura. El inventario conserva
    // su contrato y la cola sigue exigiendo datos nuevos después de guardar.
    final fuentes = await Future.wait<Object>([
      _datosOperativos(),
      _saldosInventario(),
    ]);
    final resultados = fuentes[0] as List<List<Map<String, dynamic>>>;
    final kardexRows = resultados[0];
    final stockRows = resultados[1];
    final loteItemsRows = resultados[2];
    final reservasRows = resultados[3];
    final inventarioRows = fuentes[1] as List<Map<String, dynamic>>;
    final inventarioPorItem = <String, int>{};

    final stockPorItem = <String, Map<String, int>>{};
    for (final fila in stockRows) {
      final itemId = fila['item_orden_id'] as String;
      final ubicacion = fila['ubicacion_codigo'] as String;
      final cantidad = (fila['cantidad'] as num).toInt();
      stockPorItem.putIfAbsent(itemId, () => {})[ubicacion] = cantidad;
    }

    final reservasPorItem = <String, Map<String, int>>{};
    for (final r in reservasRows) {
      final porUbicacion = reservasPorItem.putIfAbsent(
        '${r['item_id']}',
        () => {},
      );
      final u = '${r['ubicacion']['codigo']}';
      porUbicacion[u] = (porUbicacion[u] ?? 0) + (r['cantidad'] as num).toInt();
    }
    for (final r in inventarioRows) {
      final id = '${r['item_id']}';
      final u = '${r['ubicacion']}';
      final reservado = (r['reservado'] as num).toInt();
      final total = (r['libre'] as num).toInt() + reservado;
      inventarioPorItem[id] = (inventarioPorItem[id] ?? 0) + total;
      final stock = stockPorItem.putIfAbsent(id, () => {});
      stock[u] = (stock[u] ?? 0) - total;
      final reservas = reservasPorItem.putIfAbsent(id, () => {});
      reservas[u] = (reservas[u] ?? 0) - reservado;
    }
    final kardex = [
      for (final row in kardexRows)
        _kardexDesdeFila(row, stockPorItem, reservasPorItem, inventarioPorItem),
    ];

    return WmsSnapshot(kardex: kardex, lotes: _agruparLotes(loteItemsRows));
  }

  ItemKardex _kardexDesdeFila(
    Map<String, dynamic> row,
    Map<String, Map<String, int>> stockPorItem,
    Map<String, Map<String, int>> reservasPorItem,
    Map<String, int> inventarioPorItem,
  ) {
    final id = row['item_orden_id'] as String;
    final item = ItemOrden(
      id: id,
      op: row['numero_op'] as String,
      cliente: row['cliente'] as String,
      oc: (row['oc'] as String?) ?? '',
      codigo: row['codigo'] as String,
      descripcion: row['descripcion'] as String,
      talla: row['talla'] as String,
      cantidadPedida: (row['cantidad_pedida'] as num).toInt(),
      observacionOp: (row['observacion_op'] as String?) ?? '',
    );
    return ItemKardex(
      eliminada: row['admin_eliminado_en'] != null,
      item: item,
      producido: (row['producido'] as num).toInt(),
      recibido: (row['recibido'] as num).toInt(),
      despachado: (row['despachado'] as num).toInt(),
      stockInventario: inventarioPorItem[id] ?? 0,
      ubicaciones: stockPorItem[id] ?? const {},
      reservas: reservasPorItem[id] ?? const {},
      fechaEntrega: _fecha(row['fecha_ultima_entrega']),
      fechaDespacho: _fecha(row['fecha_ultimo_despacho']),
      fechaRecepcion: _fecha(row['fecha_ultima_recepcion']),
      fechaEsperadaProduccion: _fecha(row['fecha_esperada_produccion']),
      fechaEsperadaLogistica: _fecha(row['fecha_esperada_logistica']),
      pendienteReproceso: (row['pendiente_reproceso'] as num?)?.toInt() ?? 0,
      pendienteAliados: (row['pendiente_aliados'] as num?)?.toInt() ?? 0,
    );
  }

  /// `vista_lote_items_detalle` trae una fila por CADA línea; aquí se
  /// agrupan por lote (ya vienen ordenadas por fecha_envio desc, así que el
  /// orden de agrupación preserva "más recientes primero").
  List<Lote> _agruparLotes(List<Map<String, dynamic>> filas) {
    final porNumero = <String, List<Map<String, dynamic>>>{};
    final orden = <String>[];
    for (final fila in filas) {
      final numero = fila['lote_numero'] as String;
      if (!porNumero.containsKey(numero)) orden.add(numero);
      porNumero.putIfAbsent(numero, () => []).add(fila);
    }

    return [
      for (final numero in orden) _loteDesdeFilas(numero, porNumero[numero]!),
    ];
  }

  Lote _loteDesdeFilas(String numero, List<Map<String, dynamic>> filas) {
    final primera = filas.first;
    final lineas = [for (final f in filas) _lineaDesdeFila(f)];
    final pendientes = lineas.where((l) => l.enTransito).length;
    final estado =
        pendientes == 0
            ? EstadoLote.recibidoCompleto
            : (pendientes == lineas.length
                ? EstadoLote.enTransito
                : EstadoLote.recibidoParcial);
    return Lote(
      id: numero,
      operario: primera['operario_nombre'] as String,
      fechaEnvio: DateTime.parse(primera['fecha_envio'] as String).toLocal(),
      estado: estado,
      lineas: lineas,
    );
  }

  LoteLinea _lineaDesdeFila(Map<String, dynamic> row) {
    final item = ItemOrden(
      id: row['item_orden_id'] as String,
      op: row['op_numero'] as String,
      cliente: row['item_cliente'] as String,
      oc: (row['item_oc'] as String?) ?? '',
      codigo: row['item_codigo'] as String,
      descripcion: row['item_descripcion'] as String,
      talla: row['item_talla'] as String,
      cantidadPedida: (row['cantidad_pedida'] as num).toInt(),
      observacionOp: (row['observacion_op'] as String?) ?? '',
    );
    return LoteLinea(
      id: row['lote_item_id'] as String,
      item: item,
      cantidadEnviada: (row['cantidad_enviada'] as num).toInt(),
      estado: _estadoLineaDesde(row['estado'] as String),
      cantidadRecibida: (row['cantidad_recibida'] as num?)?.toInt(),
      ubicacionDestino: row['ubicacion_destino_codigo'] as String?,
      novedad: (row['novedad'] as String?) ?? '',
      fechaRecepcion: _fecha(row['fecha_recepcion']),
      esReproceso: row['origen'] == 'reproceso',
      recibidoPor: (row['recibido_por'] as String?) ?? '',
    );
  }

  EstadoLineaLote _estadoLineaDesde(String v) => switch (v) {
    'recibido_conforme' => EstadoLineaLote.recibidoConforme,
    'recibido_con_novedad' => EstadoLineaLote.recibidoConNovedad,
    _ => EstadoLineaLote.enTransito,
  };

  DateTime? _fecha(dynamic v) =>
      v == null ? null : DateTime.parse(v as String).toLocal();

  Future<String?> _idDeUbicacion(String codigo) async {
    final fila =
        await _client
            .from('ubicaciones')
            .select('id')
            .eq('codigo', codigo)
            .eq('activa', true)
            .maybeSingle();
    return fila?['id'] as String?;
  }

  Lote? _buscarLotePorNumero(String numero) {
    for (final l in _ultimo?.lotes ?? const <Lote>[]) {
      if (l.id == numero) return l;
    }
    return null;
  }

  // -------------------------------------------------------------- comandos

  @override
  Future<Result<Lote>> crearLote({
    required List<ItemCantidad> items,
    required String operario,
    String? numeroLote,
  }) async {
    if (items.isEmpty) return Err<Lote>('El lote no tiene productos.');
    try {
      final res = await _client.rpc(
        'crear_lote',
        params: {
          'p_items': [
            for (final i in items)
              {'item_orden_id': i.itemId, 'cantidad': i.cantidad},
          ],
          'p_operario_nombre': operario,
          'p_numero_lote':
              (numeroLote == null || numeroLote.trim().isEmpty)
                  ? null
                  : numeroLote.trim(),
        },
      );
      final numero = (res as Map)['numero'] as String;
      await _refrescarEnSegundoPlano();
      final lote = _buscarLotePorNumero(numero);
      if (lote == null) {
        return Err<Lote>(
          'El lote $numero se creó, pero no se pudo leer de vuelta.',
        );
      }
      return Ok<Lote>(lote);
    } on PostgrestException catch (e) {
      return Err<Lote>(e.message);
    } catch (e) {
      return Err<Lote>('Error inesperado al crear el lote: $e');
    }
  }

  @override
  Future<Result<LoteLinea>> recibirLoteLinea({
    required String loteLineaId,
    required int cantidad,
    required String ubicacion,
    required String recibidoPor,
    String nota = '',
  }) async {
    try {
      final ubicacionId = await _idDeUbicacion(ubicacion);
      if (ubicacionId == null) {
        return Err<LoteLinea>('Ubicación no válida: $ubicacion.');
      }
      await _client.rpc(
        'recibir_lote_item',
        params: {
          'p_lote_item_id': loteLineaId,
          'p_cantidad': cantidad,
          'p_ubicacion_id': ubicacionId,
          'p_nota': nota,
          'p_recibido_por': recibidoPor,
        },
      );
      await _refrescarEnSegundoPlano();
      for (final lote in _ultimo?.lotes ?? const <Lote>[]) {
        for (final linea in lote.lineas) {
          if (linea.id == loteLineaId) return Ok<LoteLinea>(linea);
        }
      }
      return Err<LoteLinea>(
        'La línea se actualizó, pero no se pudo leer de vuelta.',
      );
    } on PostgrestException catch (e) {
      return Err<LoteLinea>(e.message);
    } catch (e) {
      return Err<LoteLinea>('Error inesperado al recibir: $e');
    }
  }

  @override
  Future<Result<void>> cerrarLoteItemConFaltante({
    required String loteLineaId,
    String nota = '',
  }) async {
    try {
      await _client.rpc(
        'cerrar_lote_item_con_faltante',
        params: {'p_lote_item_id': loteLineaId, 'p_nota': nota},
      );
      await _refrescarEnSegundoPlano();
      return const Ok<void>(null);
    } on PostgrestException catch (e) {
      return Err<void>(e.message);
    } catch (e) {
      return Err<void>('Error inesperado al cerrar la línea: $e');
    }
  }

  @override
  Future<Result<void>> registrarSobrante({
    required String itemId,
    String? loteLineaId,
    required int cantidad,
    required String operario,
    String nota = '',
  }) async {
    try {
      await _client.rpc(
        'registrar_sobrante',
        params: {
          'p_item_orden_id': itemId,
          'p_lote_item_id': loteLineaId,
          'p_cantidad': cantidad,
          'p_operario_nombre': operario,
          'p_nota': nota,
        },
      );
      return const Ok<void>(null);
    } on PostgrestException catch (e) {
      return Err<void>(e.message);
    } catch (e) {
      return Err<void>('Error inesperado al registrar el sobrante: $e');
    }
  }

  @override
  Future<Result<void>> resolverSobrante({
    required String id,
    required String resolucion,
  }) async {
    try {
      await _client.rpc(
        'resolver_sobrante',
        params: {'p_id': id, 'p_resolucion': resolucion},
      );
      return const Ok<void>(null);
    } on PostgrestException catch (e) {
      return Err<void>(e.message);
    } catch (e) {
      return Err<void>('Error inesperado al resolver el sobrante: $e');
    }
  }

  @override
  Future<List<SobranteBodega>> cargarSobrantes() async {
    final filas = await _traerTodo(
      (desde, hasta) => _client
          .from('vista_sobrantes_bodega')
          .select()
          .order('fecha', ascending: false)
          .range(desde, hasta),
    );
    return [
      for (final row in filas)
        SobranteBodega(
          id: row['id'] as String,
          item: ItemOrden(
            id: row['item_orden_id'] as String,
            op: row['op_numero'] as String,
            cliente: row['item_cliente'] as String,
            oc: '',
            codigo: row['item_codigo'] as String,
            descripcion: row['item_descripcion'] as String,
            talla: row['item_talla'] as String,
            cantidadPedida: 0,
          ),
          cantidad: (row['cantidad'] as num).toInt(),
          estado: row['estado'] as String,
          operario: row['operario_nombre'] as String,
          fecha: DateTime.parse(row['fecha'] as String).toLocal(),
          nota: (row['nota'] as String?) ?? '',
          resolucion: row['resolucion'] as String?,
          fechaResolucion: _fecha(row['fecha_resolucion']),
        ),
    ];
  }

  @override
  Future<Result<void>> despachar({
    required String itemId,
    required int cantidad,
    required String ubicacion,
  }) async {
    try {
      final ubicacionId = await _idDeUbicacion(ubicacion);
      if (ubicacionId == null) {
        return Err<void>('Ubicación no válida: $ubicacion.');
      }
      await _client.rpc(
        'despachar',
        params: {
          'p_item_orden_id': itemId,
          'p_cantidad': cantidad,
          'p_ubicacion_id': ubicacionId,
        },
      );
      await _refrescarEnSegundoPlano();
      return const Ok<void>(null);
    } on PostgrestException catch (e) {
      return Err<void>(e.message);
    } catch (e) {
      return Err<void>('Error inesperado al despachar: $e');
    }
  }

  @override
  Future<List<Causal>> cargarCausales() async {
    final filas = await _client
        .from('causales_devolucion')
        .select('id, nombre')
        .eq('activa', true)
        .order('nombre');
    return [
      for (final f in (filas as List).cast<Map<String, dynamic>>())
        Causal(id: f['id'] as String, nombre: f['nombre'] as String),
    ];
  }

  @override
  Future<List<String>> cargarPersonalLogistica() async {
    final filas = await _client
        .from('personal_logistica')
        .select('nombre')
        .eq('activo', true)
        .order('nombre');
    return [
      for (final f in (filas as List).cast<Map<String, dynamic>>())
        f['nombre'] as String,
    ];
  }

  @override
  Future<Result<String>> agregarPersonalLogistica(String nombre) async {
    try {
      final res = await _client.rpc(
        'agregar_personal_logistica',
        params: {'p_nombre': nombre},
      );
      final fila = res as Map<String, dynamic>;
      return Ok<String>(fila['nombre'] as String);
    } on PostgrestException catch (e) {
      return Err<String>(e.message);
    } catch (e) {
      return Err<String>('Error inesperado al agregar el nombre: $e');
    }
  }

  @override
  Future<List<String>> cargarPersonalProduccion() async {
    final filas = await _client
        .from('personal_produccion')
        .select('nombre')
        .eq('activo', true)
        .order('nombre');
    return [
      for (final f in (filas as List).cast<Map<String, dynamic>>())
        f['nombre'] as String,
    ];
  }

  @override
  Future<Result<String>> agregarPersonalProduccion(String nombre) async {
    try {
      final res = await _client.rpc(
        'agregar_personal_produccion',
        params: {'p_nombre': nombre},
      );
      final fila = res as Map<String, dynamic>;
      return Ok<String>(fila['nombre'] as String);
    } on PostgrestException catch (e) {
      return Err<String>(e.message);
    } catch (e) {
      return Err<String>('Error inesperado al agregar el nombre: $e');
    }
  }

  @override
  Future<List<String>> cargarPersonalAliados() async {
    final filas = await _client
        .from('personal_aliados')
        .select('nombre')
        .eq('activo', true)
        .order('nombre');
    return [
      for (final f in (filas as List).cast<Map<String, dynamic>>())
        f['nombre'] as String,
    ];
  }

  @override
  Future<Result<String>> agregarPersonalAliado(String nombre) async {
    try {
      final res = await _client.rpc(
        'agregar_personal_aliado',
        params: {'p_nombre': nombre},
      );
      final fila = res as Map<String, dynamic>;
      return Ok<String>(fila['nombre'] as String);
    } on PostgrestException catch (e) {
      return Err<String>(e.message);
    } catch (e) {
      return Err<String>('Error inesperado al agregar el nombre: $e');
    }
  }

  @override
  Future<Result<void>> enviarNoConformeAliado({
    required String itemId,
    required int cantidad,
    required String causalId,
    required String operario,
    required String personaAliadoEntrega,
    String nota = '',
  }) async {
    try {
      await _client.rpc(
        'enviar_no_conforme_aliado',
        params: {
          'p_item_orden_id': itemId,
          'p_cantidad': cantidad,
          'p_causal_id': causalId,
          'p_operario_nombre': operario,
          'p_persona_aliado_entrega': personaAliadoEntrega,
          'p_nota': nota,
        },
      );
      await _refrescarEnSegundoPlano();
      return const Ok<void>(null);
    } on PostgrestException catch (e) {
      return Err<void>(e.message);
    } catch (e) {
      return Err<void>('Error inesperado al enviar a Aliados: $e');
    }
  }

  @override
  Future<Result<void>> liberarNoConformeAliado({
    required String id,
    required int cantidad,
    required String operario,
    required String personaAliadoLibera,
    String nota = '',
  }) async {
    try {
      await _client.rpc(
        'liberar_no_conforme_aliado',
        params: {
          'p_solicitud_id': id,
          'p_cantidad': cantidad,
          'p_operario_nombre': operario,
          'p_persona_aliado_libera': personaAliadoLibera,
          'p_nota': nota,
        },
      );
      await _refrescarEnSegundoPlano();
      return const Ok<void>(null);
    } on PostgrestException catch (e) {
      return Err<void>(e.message);
    } catch (e) {
      return Err<void>('Error inesperado al liberar de Aliados: $e');
    }
  }

  @override
  Future<List<NoConformeAliado>> cargarNoConformesAliados() async {
    final filas = await _traerTodo(
      (desde, hasta) => _client
          .from('vista_no_conformes_aliados')
          .select()
          .order('fecha_solicitud', ascending: false)
          .range(desde, hasta),
    );
    return [
      for (final row in filas)
        NoConformeAliado(
          id: row['id'] as String,
          item: ItemOrden(
            id: row['item_orden_id'] as String,
            op: row['op_numero'] as String,
            cliente: row['item_cliente'] as String,
            oc: '',
            codigo: row['item_codigo'] as String,
            descripcion: row['item_descripcion'] as String,
            talla: row['item_talla'] as String,
            cantidadPedida: 0,
          ),
          cantidad: (row['cantidad_solicitada'] as num).toInt(),
          causal: row['causal_nombre'] as String,
          estado: row['estado'] as String,
          usuarioSolicitud:
              row['usuario_produccion_solicitud_nombre'] as String,
          personaAliadoEntrega: row['persona_aliado_entrega'] as String,
          fechaSolicitud:
              DateTime.parse(row['fecha_solicitud'] as String).toLocal(),
          notaSolicitud: (row['nota_solicitud'] as String?) ?? '',
          cantidadLiberada: (row['cantidad_liberada'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  @override
  Future<List<LiberacionAliado>> cargarLiberacionesAliados() async {
    final filas = await _traerTodo(
      (desde, hasta) => _client
          .from('vista_liberaciones_aliados')
          .select()
          .order('fecha', ascending: false)
          .range(desde, hasta),
    );
    return [
      for (final row in filas)
        LiberacionAliado(
          id: row['id'] as String,
          solicitudId: row['solicitud_id'] as String,
          item: ItemOrden(
            id: row['item_orden_id'] as String,
            op: row['op_numero'] as String,
            cliente: row['item_cliente'] as String,
            oc: (row['item_oc'] as String?) ?? '',
            codigo: row['item_codigo'] as String,
            descripcion: row['item_descripcion'] as String,
            talla: row['item_talla'] as String,
            cantidadPedida: (row['cantidad_pedida'] as num?)?.toInt() ?? 0,
          ),
          cantidad: (row['cantidad'] as num).toInt(),
          tipo: (row['es_entrega_completa'] as bool) ? 'completa' : 'parcial',
          operario: row['usuario_produccion_nombre'] as String,
          personaAliado: row['persona_aliado_libera'] as String,
          fecha: DateTime.parse(row['fecha'] as String).toLocal(),
          nota: (row['nota'] as String?) ?? '',
          cantidadTotalSolicitud:
              (row['cantidad_solicitada'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  @override
  Future<Result<void>> registrarNoConforme({
    required String itemId,
    required int cantidad,
    required String causalId,
    required String operario,
    required String recibidoDeProduccion,
    String nota = '',
  }) async {
    try {
      await _client.rpc(
        'registrar_no_conforme',
        params: {
          'p_item_orden_id': itemId,
          'p_cantidad': cantidad,
          'p_causal_id': causalId,
          'p_operario_nombre': operario,
          'p_nota': nota,
          'p_recibido_de_produccion': recibidoDeProduccion,
        },
      );
      await _refrescarEnSegundoPlano();
      return const Ok<void>(null);
    } on PostgrestException catch (e) {
      return Err<void>(e.message);
    } catch (e) {
      return Err<void>('Error inesperado al registrar el no conforme: $e');
    }
  }

  @override
  Future<Result<void>> liberarNoConforme({
    required String itemId,
    required int cantidad,
    required String operario,
    required String recibidoPorLogistica,
    String nota = '',
  }) async {
    try {
      await _client.rpc(
        'liberar_no_conforme',
        params: {
          'p_item_orden_id': itemId,
          'p_cantidad': cantidad,
          'p_operario_nombre': operario,
          'p_nota': nota,
          'p_recibido_por_logistica': recibidoPorLogistica,
        },
      );
      await _refrescarEnSegundoPlano();
      return const Ok<void>(null);
    } on PostgrestException catch (e) {
      return Err<void>(e.message);
    } catch (e) {
      return Err<void>('Error inesperado al liberar: $e');
    }
  }

  @override
  Future<List<Liberacion>> cargarLiberaciones() async {
    final filas = await _traerTodo(
      (desde, hasta) => _client
          .from('vista_liberaciones')
          .select()
          .order('creado_en', ascending: false)
          .range(desde, hasta),
    );
    return [
      for (final row in filas)
        Liberacion(
          id: row['id'] as String,
          item: ItemOrden(
            id: row['item_orden_id'] as String,
            op: row['op_numero'] as String,
            cliente: row['item_cliente'] as String,
            oc: '',
            codigo: row['item_codigo'] as String,
            descripcion: row['item_descripcion'] as String,
            talla: row['item_talla'] as String,
            cantidadPedida: 0,
          ),
          cantidad: (row['cantidad'] as num).toInt(),
          operario: row['operario_nombre'] as String,
          fecha: DateTime.parse(row['creado_en'] as String).toLocal(),
          nota: (row['nota'] as String?) ?? '',
          recibidoPorLogistica:
              (row['recibido_por_logistica'] as String?) ?? '',
        ),
    ];
  }

  @override
  Future<List<Devolucion>> cargarDevoluciones() async {
    final filas = await _traerTodo(
      (desde, hasta) => _client
          .from('vista_devoluciones')
          .select()
          .order('creado_en', ascending: false)
          .range(desde, hasta),
    );
    return [
      for (final row in filas)
        Devolucion(
          id: row['id'] as String,
          item: ItemOrden(
            id: row['item_orden_id'] as String,
            op: row['op_numero'] as String,
            cliente: row['item_cliente'] as String,
            oc: '',
            codigo: row['item_codigo'] as String,
            descripcion: row['item_descripcion'] as String,
            talla: row['item_talla'] as String,
            cantidadPedida: 0,
          ),
          cantidad: (row['cantidad'] as num).toInt(),
          causal: row['causal_nombre'] as String,
          operario: row['operario_nombre'] as String,
          fecha: DateTime.parse(row['creado_en'] as String).toLocal(),
          nota: (row['nota'] as String?) ?? '',
          recibidoDeProduccion:
              (row['recibido_de_produccion'] as String?) ?? '',
        ),
    ];
  }
}
