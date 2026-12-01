import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbiloq_wms/core/theme/app_theme.dart';
import 'package:orbiloq_wms/features/masiva/masiva_repository.dart';
import 'package:orbiloq_wms/features/masiva/presentation/masiva_registrar_empaque_dialog.dart';

class _ListState {
  _ListState({String? state, int count = 3}) {
    kits = [
      for (var n = 1; n <= count; n++)
        {
          'id': 'k$n',
          'numero_persona': n,
          'nombre': 'Persona de prueba $n',
          'empacador_id': state == null ? null : 'a',
          'empacador': state == null ? null : 'Operario A',
          'asignacion_id': state == null ? null : 'j1',
          'armado': state == 'finalizado' ? '2026-11-30T10:00:00Z' : null,
        },
    ];
    assignments = [
      if (state != null)
        {
          'id': 'j1',
          'empacador_id': 'a',
          'estado': state,
          'desde': 1,
          'hasta': count,
          'segundos': 45,
        },
    ];
  }

  late final List<MasivaJson> kits;
  late final List<MasivaJson> assignments;

  MasivaJson data(String list) => {
    'lista': list,
    'total': kits.length,
    'terminados': kits.where((k) => k['armado'] != null).length,
    'pendientes': kits.where((k) => k['armado'] == null).length,
    'kits': [
      for (final k in kits) {...k},
    ],
    'asignaciones': [
      for (final a in assignments) {...a},
    ],
  };
}

class _FlowFixture {
  final lists = <String, _ListState>{'88': _ListState()};
  final writes = <MasivaJson>[];
  Completer<void>? gate;
  bool fail = false;

  Future<MasivaJson> consult(String list) async {
    final state = lists[list];
    if (state == null) throw const MasivaError('Lista no encontrada');
    return state.data(list);
  }

  Future<MasivaJson> save(MasivaJson payload) async {
    writes.add({...payload});
    await gate?.future;
    if (fail) throw const MasivaError('Fallo de conexión de prueba');
    final list = lists[payload['lista']]!;
    final action = payload['accion'];
    if (action == 'pausar' || action == 'continuar') {
      final assignment = list.assignments.singleWhere(
        (a) => a['id'] == payload['asignacion_id'],
      );
      assignment['estado'] = action == 'pausar' ? 'pausado' : 'en_curso';
      return {'kits': 0, 'asignacion_id': assignment['id']};
    }
    final selected =
        list.kits.where((k) {
          if (payload['alcance'] == 'rango') {
            return (k['numero_persona'] as int) >= payload['desde'] &&
                (k['numero_persona'] as int) <= payload['hasta'];
          }
          if (payload['alcance'] == 'pendientes' ||
              (action == 'registrar' && payload['alcance'] == 'todos')) {
            return k['armado'] == null &&
                (k['empacador_id'] == null ||
                    k['empacador_id'] == payload['empacador_id']);
          }
          return true;
        }).toList();
    if (action == 'iniciar') {
      // El servidor rechaza iniciar kits ya asignados: la UI debe anticiparlo.
      if (selected.any((k) => k['asignacion_id'] != null)) {
        throw const MasivaError(
          'Estos kits ya tienen asignación; usa Continuar',
        );
      }
      final id = 'j${list.assignments.length + 1}';
      list.assignments.add({
        'id': id,
        'empacador_id': payload['empacador_id'],
        'estado': 'en_curso',
        'desde': selected.first['numero_persona'],
        'hasta': selected.last['numero_persona'],
        'segundos': 0,
      });
      for (final k in selected) {
        k['empacador_id'] = payload['empacador_id'];
        k['empacador'] = 'Operario A';
        k['asignacion_id'] = id;
      }
    } else {
      for (final k in selected) {
        k['empacador_id'] = payload['empacador_id'];
        k['armado'] ??= '2026-11-30T11:00:00Z';
      }
      for (final a in list.assignments) {
        if (selected.any((k) => k['asignacion_id'] == a['id'])) {
          a['estado'] = 'finalizado';
        }
      }
    }
    return {
      'kits': selected.length,
      'total_lista': list.kits.length,
      'nuevos': selected.length,
    };
  }
}

Future<void> _mount(
  WidgetTester tester,
  _FlowFixture repo,
  Size size, {
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.kardex(TemaModo.corporativo),
      home: Builder(
        builder:
            (context) => Scaffold(
              body: TextButton(
                onPressed:
                    () => showDialog<void>(
                      context: context,
                      builder:
                          (_) => MasivaRegistrarEmpaqueDialog(
                            people: const [
                              {'id': 'a', 'nombre': 'Operario A'},
                              {'id': 'b', 'nombre': 'Operario B'},
                            ],
                            initialLista: '88',
                            consultar: repo.consult,
                            registrar: repo.save,
                          ),
                    ),
                child: const Text('Abrir'),
              ),
            ),
      ),
    ),
  );
  await tester.tap(find.text('Abrir'));
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.byWidgetPredicate(
  (w) =>
      w is DropdownButtonFormField<String> && w.decoration.labelText == label,
);

List<String?> _actions(WidgetTester tester) =>
    tester
        .widget<DropdownButton<String>>(
          find.descendant(
            of: _field('Qué quieres registrar'),
            matching: find.byType(DropdownButton<String>),
          ),
        )
        .items!
        .map((item) => item.value)
        .toList();

String? _action(WidgetTester tester) =>
    tester
        .widget<DropdownButtonFormField<String>>(
          _field('Qué quieres registrar'),
        )
        .initialValue;

Future<void> _choose(WidgetTester tester, String label, String option) async {
  final field = _field(label);
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

Future<void> _submit(WidgetTester tester, String label) async {
  final button = find.widgetWithText(FilledButton, label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _capture(
  WidgetTester tester,
  String label,
  double width, {
  Finder? anchor,
}) async {
  await tester.ensureVisible(anchor ?? find.byType(FilledButton).last);
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final scene = tester.binding.renderViews.single.debugLayer!.buildScene(
      ui.SceneBuilder(),
    );
    try {
      final image = await scene.toImage(
        tester.view.physicalSize.width.toInt(),
        tester.view.physicalSize.height.toInt(),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '.dart_tool/masiva-registro-$label-${width.toInt()}.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    } finally {
      scene.dispose();
    }
  });
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final family in ['Roboto', 'sans-serif', 'ConductorSans']) {
      await (FontLoader(family)
            ..addFont(
              rootBundle.load('assets/fonts/LiberationSans-Regular.ttf'),
            )
            ..addFont(rootBundle.load('assets/fonts/LiberationSans-Bold.ttf')))
          .load();
    }
    await (FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  tearDown(() {
    final binding = TestWidgetsFlutterBinding.instance;
    final view = binding.platformDispatcher.views.first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
    binding.platformDispatcher.clearTextScaleFactorTestValue();
  });

  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('nueva inicia, pausa, continúa y registra a $width', (
      tester,
    ) async {
      final repo = _FlowFixture();
      await _mount(tester, repo, Size(width, 800));
      expect(_actions(tester), ['iniciar']);
      expect(_action(tester), 'iniciar');
      await _choose(tester, 'Empacador', 'Operario A');
      await _capture(tester, 'nuevo', width);
      await _submit(tester, 'Iniciar empaque');
      expect(repo.writes.single['accion'], 'iniciar');
      expect(repo.writes.single['alcance'], 'todos');
      expect(_actions(tester), ['pausar', 'registrar']);
      expect(_action(tester), 'pausar');
      await tester.ensureVisible(_field('Qué quieres registrar'));
      await _capture(tester, 'en-curso', width);
      await _submit(tester, 'Pausar');
      expect(repo.writes.last['asignacion_id'], 'j1');
      expect(repo.writes.last.containsKey('alcance'), isFalse);
      expect(_actions(tester), ['continuar']);
      expect(_action(tester), 'continuar');
      await tester.ensureVisible(_field('Qué quieres registrar'));
      await _capture(tester, 'en-pausa', width);
      await _submit(tester, 'Continuar');
      expect(_actions(tester), ['pausar', 'registrar']);
      await _choose(
        tester,
        'Qué quieres registrar',
        'Registrar kits terminados',
      );
      await _capture(
        tester,
        'registrar-pendientes',
        width,
        anchor: find.text('Kits por registrar para Operario A: 3'),
      );
      await _submit(tester, 'Registrar terminados');
      expect(repo.writes.last['accion'], 'registrar');
      expect(repo.writes.last['kits_esperados'], hasLength(3));
      expect(repo.writes.last.containsKey('confirmar_responsable'), isFalse);
      expect(find.text('Pendientes: 0'), findsOneWidget);
      expect(_actions(tester), ['registrar']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'asignada en curso selecciona dueño y solo ofrece pausa o registro',
    (tester) async {
      final repo = _FlowFixture()..lists['88'] = _ListState(state: 'en_curso');
      await _mount(tester, repo, const Size(390, 650), scale: 1.3);
      expect(_actions(tester), ['pausar', 'registrar']);
      expect(_action(tester), 'pausar');
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(_field('Empacador'))
            .initialValue,
        'a',
      );
      await _submit(tester, 'Pausar');
      expect(repo.writes.single['empacador_id'], 'a');
      expect(repo.writes.single['asignacion_id'], 'j1');
      expect(_actions(tester), ['continuar']);
      expect(tester.takeException(), isNull);
    },
  );

  for (final state in ['pausado', 'pendiente']) {
    testWidgets('$state ofrece únicamente continuar y conserva asignación', (
      tester,
    ) async {
      final repo = _FlowFixture()..lists['88'] = _ListState(state: state);
      await _mount(tester, repo, const Size(768, 800));
      expect(_actions(tester), ['continuar']);
      expect(_action(tester), 'continuar');
      await _submit(tester, 'Continuar');
      expect(repo.writes.single['asignacion_id'], 'j1');
      expect(_actions(tester), ['pausar', 'registrar']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('rangos mixtos cambian acciones según asignación elegida', (
    tester,
  ) async {
    final list = _ListState(state: 'pausado', count: 4);
    list.assignments.first['hasta'] = 2;
    list.assignments.add({
      'id': 'j2',
      'empacador_id': 'a',
      'estado': 'en_curso',
      'desde': 3,
      'hasta': 4,
      'segundos': 20,
    });
    for (final k in list.kits.skip(2)) {
      k['asignacion_id'] = 'j2';
    }
    final repo = _FlowFixture()..lists['88'] = list;
    await _mount(tester, repo, const Size(768, 800));
    expect(_actions(tester), ['pausar', 'registrar']);
    await _choose(tester, 'Asignación del empacador', '1–2 · En pausa · 45 s');
    expect(_actions(tester), ['continuar']);
    expect(find.text('2 kits en el alcance seleccionado'), findsOneWidget);
    await _choose(tester, 'Asignación del empacador', '3–4 · En curso · 20 s');
    await _submit(tester, 'Pausar');
    expect(repo.writes.single['asignacion_id'], 'j2');
    expect(_field('Qué quieres registrar'), findsNothing);
    expect(find.textContaining('Selecciona la asignación'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nuevo rango no inicia kits que ya tienen tiempo registrado', (
    tester,
  ) async {
    final list = _ListState(state: 'pausado', count: 4);
    list.assignments.first['hasta'] = 2;
    for (final k in list.kits.skip(2)) {
      k['asignacion_id'] = null;
      k['empacador_id'] = null;
    }
    final repo = _FlowFixture()..lists['88'] = list;
    await _mount(tester, repo, const Size(390, 800));
    await _choose(
      tester,
      'Asignación del empacador',
      'Kits sin iniciar · nuevo rango',
    );
    expect(_actions(tester), ['iniciar']);
    await tester.enterText(find.byKey(const ValueKey('empaque-desde')), '1');
    await tester.enterText(find.byKey(const ValueKey('empaque-hasta')), '4');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('tiene kits con tiempo registrado'),
      findsOneWidget,
    );
    final start = find.widgetWithText(FilledButton, 'Iniciar empaque');
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    expect(repo.writes, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('empaque-desde')), '3');
    await tester.pumpAndSettle();
    await _submit(tester, 'Iniciar empaque');
    expect(repo.writes.single['alcance'], 'rango');
    expect(repo.writes.single['desde'], 3);
    expect(repo.writes.single['hasta'], 4);
    expect(list.kits.take(2).every((k) => k['asignacion_id'] == 'j1'), isTrue);
    expect(_actions(tester), ['pausar', 'registrar']);
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 390.0, 768.0, 1440.0]) {
    testWidgets(
      'muestra los responsables de la lista y permite cambiar a $width',
      (tester) async {
        final list = _ListState(state: 'en_curso', count: 4);
        list.assignments.first['hasta'] = 2;
        list.assignments.add({
          'id': 'j2',
          'empacador_id': 'b',
          'estado': 'pausado',
          'desde': 3,
          'hasta': 4,
          'segundos': 30,
        });
        for (final k in list.kits.skip(2)) {
          k['asignacion_id'] = 'j2';
          k['empacador_id'] = 'b';
          k['empacador'] = 'Operario B';
        }
        final repo = _FlowFixture()..lists['88'] = list;
        await _mount(
          tester,
          repo,
          Size(width, 800),
          scale: width == 390 ? 1.3 : 1,
        );
        final summary = find.byKey(const ValueKey('empaque-asignados'));
        expect(
          find.descendant(
            of: summary,
            matching: find.text('Empacadores asignados'),
          ),
          findsOneWidget,
        );
        for (final name in ['Operario A', 'Operario B']) {
          expect(
            find.descendant(of: summary, matching: find.text(name)),
            findsOneWidget,
          );
        }
        expect(
          tester
              .widget<DropdownButtonFormField<String>>(_field('Empacador'))
              .initialValue,
          'a',
        );
        expect(_actions(tester), ['pausar', 'registrar']);
        expect(repo.writes, isEmpty);
        await _capture(tester, 'asignados', width, anchor: summary);
        await _choose(tester, 'Empacador', 'Operario B');
        expect(_actions(tester), ['continuar']);
        await _submit(tester, 'Continuar');
        expect(repo.writes.single['empacador_id'], 'b');
        expect(repo.writes.single['asignacion_id'], 'j2');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('cambiar lista recalcula estado y no conserva dueño anterior', (
    tester,
  ) async {
    final repo =
        _FlowFixture()
          ..lists['88'] = _ListState(state: 'pausado')
          ..lists['99'] = _ListState();
    await _mount(tester, repo, const Size(1440, 800));
    expect(_actions(tester), ['continuar']);
    final input = find.byKey(const ValueKey('empaque-lista'));
    await tester.ensureVisible(input);
    await tester.enterText(input, '99');
    await tester.pumpAndSettle();
    expect(_field('Qué quieres registrar'), findsNothing);
    await tester.tap(find.text('Consultar lista'));
    await tester.pumpAndSettle();
    expect(_actions(tester), ['iniciar']);
    expect(find.text('Pendiente por asignar'), findsOneWidget);
    expect(find.byKey(const ValueKey('empaque-asignados')), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Iniciar empaque'),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<DropdownButtonFormField<String>>(_field('Empacador'))
          .initialValue,
      isNull,
    );
    expect(repo.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'muestra al responsable histórico inactivo de los kits, sin permitir registrar a su nombre',
    (tester) async {
      final list = _ListState(state: 'finalizado');
      list.assignments.first['empacador_id'] = 'retirado';
      for (final kit in list.kits) {
        kit['empacador_id'] = 'retirado';
        kit['empacador'] = 'Empacador histórico';
      }
      list.assignments.add({
        'id': 'j-antigua',
        'empacador_id': 'b',
        'estado': 'finalizado',
      });
      final repo = _FlowFixture()..lists['88'] = list;
      await _mount(tester, repo, const Size(390, 800));
      final selector = _field('Empacador');
      expect(
        tester.widget<DropdownButtonFormField<String>>(selector).initialValue,
        'retirado',
      );
      expect(
        find.descendant(
          of: selector,
          matching: find.text('Empacador histórico'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('empaque-asignados')), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Registrar terminados'),
            )
            .onPressed,
        isNull,
      );
      expect(repo.writes, isEmpty);
    },
  );

  testWidgets('error mantiene acción, asignación y UUID sin doble envío', (
    tester,
  ) async {
    final repo =
        _FlowFixture()
          ..lists['88'] = _ListState(state: 'pausado')
          ..gate = Completer<void>()
          ..fail = true;
    await _mount(tester, repo, const Size(768, 800));
    final button = find.widgetWithText(FilledButton, 'Continuar');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(repo.writes, hasLength(1));
    repo.gate!.complete();
    repo.gate = null;
    await tester.pumpAndSettle();
    expect(_actions(tester), ['continuar']);
    expect(find.text('Fallo de conexión de prueba'), findsOneWidget);
    final request = repo.writes.single['request_id'];
    repo.fail = false;
    await _submit(tester, 'Continuar');
    expect(repo.writes.last['request_id'], request);
    expect(repo.writes.last['asignacion_id'], 'j1');
    expect(_actions(tester), ['pausar', 'registrar']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('consulta fallida oculta acciones de la lista anterior', (
    tester,
  ) async {
    final repo = _FlowFixture()..lists['88'] = _ListState(state: 'pausado');
    await _mount(tester, repo, const Size(768, 800));
    final input = find.byKey(const ValueKey('empaque-lista'));
    await tester.ensureVisible(input);
    await tester.enterText(input, '404');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Consultar lista'));
    await tester.pumpAndSettle();
    expect(find.text('Lista no encontrada'), findsOneWidget);
    expect(_field('Qué quieres registrar'), findsNothing);
    expect(repo.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'lista finalizada impide un nuevo registro al cambiar de empacador',
    (tester) async {
      final repo =
          _FlowFixture()..lists['88'] = _ListState(state: 'finalizado');
      await _mount(tester, repo, const Size(768, 800));
      expect(_actions(tester), ['registrar']);
      await _choose(tester, 'Empacador', 'Operario B');
      expect(_actions(tester), ['registrar']);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Registrar terminados'),
            )
            .onPressed,
        isNull,
      );
      expect(repo.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
