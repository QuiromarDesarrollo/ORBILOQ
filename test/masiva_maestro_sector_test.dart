import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbiloq_wms/core/theme/app_theme.dart';
import 'package:orbiloq_wms/features/masiva/presentation/masiva_maestro_tabla.dart';

const _rows = <Map<String, dynamic>>[
  {
    'lista': '00158',
    'cliente': 'Colsubsidio',
    'ciudad': 'Bogotá',
    'sede': 'Sede de prueba',
    'sector': 'TRANSPORTADORA',
    'estado': 'POR EMPACAR',
    'kits_totales': 2,
    'kits_validados': 0,
    'kits_empacados': 0,
  },
  {
    'lista': '00159',
    'cliente': 'Colsubsidio',
    'ciudad': 'Bogotá',
    'sede': 'Sede de prueba',
    'sector': '',
    'estado': 'EMPAQUE PARCIAL',
    'kits_totales': 3,
    'kits_validados': 1,
    'kits_empacados': 1,
  },
];
const _options = <String, List<String>>{
  'ciudad': ['Bogotá', 'Medellín'],
  'sector': ['TRANSPORTADORA', 'ENTREGA DIRECTA', 'SECTOR DE OTRA PÁGINA', ''],
};

class _Fixture {
  Map<String, Set<String>> filters = {
    'ciudad': {'Bogotá'},
  };
  final writes = <Map<String, Set<String>>>[];
}

Future<void> _mount(
  WidgetTester tester,
  _Fixture fixture,
  double width, {
  bool loading = false,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.kardex(TemaModo.corporativo),
      home: Scaffold(
        body: StatefulBuilder(
          builder:
              (context, setState) => SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: MasivaMaestroTabla(
                  base: false,
                  filas: _rows,
                  filtros: fixture.filters,
                  opciones: _options,
                  cargando: loading,
                  onFiltrosChanged: (value) {
                    fixture.writes.add(value);
                    setState(() => fixture.filters = value);
                  },
                  onAbrir: (_) {},
                ),
              ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openSector(WidgetTester tester, double width) async {
  if (width < 700) {
    final filter = find.text('Filtrar columnas');
    await tester.ensureVisible(filter);
    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sector').last);
  } else {
    final filter = find.byKey(const ValueKey('maestro-filter-sector'));
    await tester.ensureVisible(filter);
    await tester.tap(filter);
  }
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final scene = tester.binding.renderViews.single.debugLayer!.buildScene(
      ui.SceneBuilder(),
    );
    try {
      final image = await scene.toImage(
        tester.view.physicalSize.width.toInt(),
        tester.view.physicalSize.height.toInt(),
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '.dart_tool/$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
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
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
  });

  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('Sector muestra el valor y filtra facetas globales a $width', (
      tester,
    ) async {
      final fixture = _Fixture();
      final original = fixture.filters;
      await _mount(tester, fixture, width);
      if (width < 700) {
        await tester.tap(find.text('Ver todos los datos').first);
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(
          tester.element(find.text('TRANSPORTADORA').first),
          alignment: .35,
        );
      } else {
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const ValueKey('maestro-filter-sector'))),
          alignment: .8,
        );
      }
      expect(find.text('TRANSPORTADORA'), findsOneWidget);
      await tester.pumpAndSettle();
      await _capture(tester, 'masiva-sector-${width.toInt()}');
      await _openSector(tester, width);
      expect(
        find.widgetWithText(CheckboxListTile, 'SECTOR DE OTRA PÁGINA'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(CheckboxListTile, 'Sin registrar'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(CheckboxListTile, 'TRANSPORTADORA'));
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'SECTOR DE OTRA PÁGINA'),
      );
      await tester.pumpAndSettle();
      await _capture(tester, 'masiva-sector-filtro-${width.toInt()}');
      await tester.tap(find.text('APLICAR FILTRO'));
      await tester.pumpAndSettle();
      expect(fixture.filters, {
        'ciudad': {'Bogotá'},
        'sector': {'TRANSPORTADORA', 'SECTOR DE OTRA PÁGINA'},
      });
      expect(original, {
        'ciudad': {'Bogotá'},
      });
      // La tabla emite el filtro al servidor y no filtra esta página en memoria.
      expect(find.text(width < 700 ? 'Lista 00158' : '00158'), findsOneWidget);
      expect(find.text('2 filtros activos'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Sector permite sin registrar y conserva filtros al limpiar solo su selección',
    (tester) async {
      final fixture =
          _Fixture()
            ..filters = {
              'ciudad': {'Bogotá'},
              'sector': {'TRANSPORTADORA'},
            };
      await _mount(tester, fixture, 1440);
      await _openSector(tester, 1440);
      await tester.tap(find.widgetWithText(CheckboxListTile, 'TRANSPORTADORA'));
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Sin registrar'));
      await tester.tap(find.text('APLICAR FILTRO'));
      await tester.pumpAndSettle();
      expect(fixture.filters, {
        'ciudad': {'Bogotá'},
        'sector': {''},
      });
      await _openSector(tester, 1440);
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Sin registrar'));
      await tester.tap(find.text('APLICAR FILTRO'));
      await tester.pumpAndSettle();
      expect(fixture.filters, {
        'ciudad': {'Bogotá'},
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Cancelar Sector no modifica filtros; limpiar tabla retira todos',
    (tester) async {
      final fixture =
          _Fixture()
            ..filters = {
              'ciudad': {'Bogotá'},
              'sector': {'TRANSPORTADORA'},
            };
      await _mount(tester, fixture, 390);
      await _openSector(tester, 390);
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'ENTREGA DIRECTA'),
      );
      await tester.tap(find.text('CANCELAR'));
      await tester.pumpAndSettle();
      expect(fixture.writes, isEmpty);
      expect(fixture.filters['sector'], {'TRANSPORTADORA'});
      await tester.tap(find.text('Limpiar filtros'));
      await tester.pumpAndSettle();
      expect(fixture.filters, isEmpty);
      expect(find.text('2 filtros activos'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
