import 'dart:async';

/// Comparte únicamente la solicitud que sigue pendiente. No conserva datos ni
/// errores una vez resuelta, y nunca combina usuarios o sesiones diferentes.
class LecturasEnCurso {
  final _pendientes = <(Object?, Object), Future<dynamic>>{};

  Future<T> leer<T>({
    required Object clave,
    required Object? sesion,
    required Future<T> Function() consultar,
  }) {
    final contexto = (sesion, clave);
    final pendiente = _pendientes[contexto];
    if (pendiente != null) return pendiente as Future<T>;
    final lectura = Future<T>.sync(consultar);
    _pendientes[contexto] = lectura;
    void retirar() {
      if (identical(_pendientes[contexto], lectura)) {
        _pendientes.remove(contexto);
      }
    }

    unawaited(
      lectura.then<void>(
        (_) => retirar(),
        onError: (Object _, StackTrace _) => retirar(),
      ),
    );
    return lectura;
  }
}
