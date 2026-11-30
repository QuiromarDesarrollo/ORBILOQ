import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:orbiloq_wms/application/auth_providers.dart';
import 'package:orbiloq_wms/core/result.dart';
import 'package:orbiloq_wms/data/auth_repository.dart';
import 'package:orbiloq_wms/features/auth/presentation/login_page.dart';

class _Cliente extends Fake implements SupabaseClient {}

class _Autenticacion extends AuthRepository {
  _Autenticacion() : super(_Cliente());
  int llamadas = 0;
  Completer<Result<void>> pendiente = Completer<Result<void>>();
  @override
  Future<Result<void>> iniciarSesion(String usuario, String clave) {
    llamadas++;
    return pendiente.future;
  }
}

void main() {
  testWidgets(
    'Enter repetido comparte un intento y permite reintentar tras rechazo',
    (tester) async {
      final repo = _Autenticacion();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: LoginPage()),
        ),
      );
      final usuario = find.byType(TextField).at(0);
      final clave = find.byType(TextField).at(1);
      await tester.enterText(usuario, 'PRUEBA');
      await tester.enterText(clave, 'CLAVE SINTETICA');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.showKeyboard(clave);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      final intentos = repo.llamadas;
      repo.pendiente.complete(const Err<void>('Rechazo sintético'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(intentos, 1);
      expect(find.text('Rechazo sintético'), findsOneWidget);
      await tester.tap(find.text('Cerrar aviso').last);
      await tester.pump(const Duration(milliseconds: 300));
      repo.pendiente = Completer<Result<void>>();
      await tester.ensureVisible(find.text('Iniciar sesión'));
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pump();
      expect(repo.llamadas, 2);
      repo.pendiente.complete(const Err<void>('Segundo rechazo sintético'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Segundo rechazo sintético'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
