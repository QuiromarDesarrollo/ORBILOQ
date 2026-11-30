import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../application/auth_providers.dart';
import '../core/inventario_entorno.dart';
import 'lecturas_en_curso.dart';

typedef InventarioFila = Map<String, dynamic>;

class InventarioRepository {
  InventarioRepository(this.client);
  final SupabaseClient client;
  final _lecturas = LecturasEnCurso();
  int _revisionLecturas = 0;

  Future<dynamic> ejecutar(String funcion, InventarioFila parametros) async {
    // Una consulta posterior a una operación no debe unirse a una lectura
    // iniciada antes de guardar, ni siquiera si la respuesta se perdió.
    _revisionLecturas++;
    try {
      return await client.rpc(funcion, params: parametros);
    } finally {
      _revisionLecturas++;
    }
  }

  Future<InventarioFila> listar(String buscar, int pagina) async =>
      Map<String, dynamic>.from(
        await _leer('inventario_listar', {
              'p_buscar': buscar,
              'p_pagina': pagina,
            })
            as Map,
      );

  Future<List<InventarioFila>> filas(
    String funcion,
    InventarioFila parametros,
  ) async =>
      (await _leer(funcion, parametros) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  // Solo lecturas: una escritura lenta puede haber sido confirmada en servidor.
  Future<dynamic> _leer(
    String funcion,
    InventarioFila parametros,
  ) => _lecturas.leer<dynamic>(
    clave: (_revisionLecturas, funcion, jsonEncode(parametros)),
    sesion: (
      client.auth.currentUser?.id,
      client.auth.currentSession?.accessToken,
    ),
    consultar:
        () => client
            .rpc(funcion, params: parametros)
            .timeout(
              const Duration(seconds: 20),
              onTimeout:
                  () =>
                      throw TimeoutException(
                        'La consulta de inventario tardó demasiado. Revisa la conexión y pulsa Reintentar.',
                      ),
            ),
  );
}

final inventarioRepositoryProvider = Provider<InventarioRepository?>(
  (ref) =>
      ref.watch(usarSupabaseProvider) && inventarioEnPruebas
          ? InventarioRepository(Supabase.instance.client)
          : null,
);
