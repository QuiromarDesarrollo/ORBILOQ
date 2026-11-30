import 'features/ciclos/presentation/dashboard_catalogo.dart';
import 'package:orbiloq_wms/shared/widgets/wms_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'application/auth_providers.dart';
import 'core/conductor_entorno.dart';
import 'core/masiva_entorno.dart';
import 'features/masiva/presentation/masiva_page.dart';
import 'domain/sesion.dart';
import 'features/conductor/presentation/conductor_page.dart';
import 'application/providers.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/login_page.dart';
import 'features/kardex/presentation/kardex_page.dart';

class OrbiloqWmsApp extends ConsumerWidget {
  const OrbiloqWmsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usarSupabase = ref.watch(usarSupabaseProvider);
    final modoTema = ref.watch(temaProvider);

    return MaterialApp(
      title: 'ORBILOQ WMS',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.kardex(modoTema),
      // En modo de datos de prueba (sin Supabase configurado) no hay login:
      // se entra directo al kardex, igual que antes.
      home: usarSupabase ? const _PuertaDeEntrada() : const KardexPage(),
    );
  }
}

/// Decide entre la pantalla de login y el kardex segÃºn si hay una sesiÃ³n
/// vÃ¡lida. Reacciona sola a inicios y cierres de sesiÃ³n.
class _PuertaDeEntrada extends ConsumerWidget {
  const _PuertaDeEntrada();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sesion = ref.watch(usuarioSesionProvider);
    final pal = palOf(context);
    return sesion.when(
      loading: () => Scaffold(backgroundColor: pal.bg, body: WmsLoadingPanel()),
      error: (_, __) => Scaffold(
        body: Center(child: TextButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('No se pudo verificar la sesión. Reintentar'),
          onPressed: () => ref.invalidate(usuarioSesionProvider),
        )),
      ),
      data:
          (usuario) =>
              usuario == null
                  ? const LoginPage()
                  : masivaHabilitada() &&
                      usuario.tieneRol(RolCuenta.masiva) &&
                      usuario.areas.isEmpty
                  ? const MasivaPage()
                  : conductorHabilitado() &&
                      usuario.tieneRol(RolCuenta.conductor) &&
                      usuario.areas.isEmpty
                  ? const ConductorPage()
                  : usuario.soloGerencia
                  ? const DashboardCatalogoPage()
                  : const KardexPage(),
    );
  }
}
