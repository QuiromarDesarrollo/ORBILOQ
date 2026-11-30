import 'dart:async';
import 'package:excel/excel.dart' as xlsx;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbiloq_wms/features/masiva/masiva_repository.dart';
import 'package:orbiloq_wms/features/masiva/presentation/masiva_maestro_tabla.dart';
import 'masiva_ui_test.dart' show MasivaFixture, mount;

class ExportAuditPicker extends FilePicker {
  Uint8List? bytes;
  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    this.bytes = bytes;
    return null;
  }
}

class TwoOperationsAudit extends MasivaFixture {
  final firstExport = Completer<void>();
  bool failExport = false;
  @override
  Future<MasivaJson> consultar({
    String? operacion,
    String vista = 'resumen',
    String buscar = '',
    String lista = '',
    int pagina = 1,
  }) async {
    if (operacion == null) {
      return {
        'operaciones': [
          {
            'id': 'demo',
            'nombre': 'OPERACION A',
            'cliente': 'CLIENTE A',
            'estado': 'activa',
          },
          {
            'id': 'other',
            'nombre': 'OPERACION B',
            'cliente': 'CLIENTE B',
            'estado': 'activa',
          },
        ],
      };
    }
    return super.consultar(
      operacion: operacion,
      vista: vista,
      buscar: buscar,
      lista: lista,
      pagina: pagina,
    );
  }

  @override
  Future<MasivaJson> consultarMaestro({
    required String operacion,
    required String vista,
    String buscar = '',
    Map<String, Set<String>> filtros = const {},
    int pagina = 1,
    int tamano = 30,
    String fechaTipo = 'fecha_carga',
    String? desde,
    String? hasta,
    bool incluirOpciones = true,
  }) async {
    maestroConsultas.add({
      'operacion': operacion,
      'pagina': pagina,
      'tamano': tamano,
      'buscar': buscar,
      'incluir_opciones': incluirOpciones,
    });
    final all = List<MasivaJson>.generate(
      1001,
      (i) => {
        'lista': '${i + 1}',
        'cliente': operacion == 'demo' ? 'CLIENTE A' : 'CLIENTE B',
        'estado': 'POR EMPACAR',
      },
    );
    final result = <String, dynamic>{
      'filas': all.skip((pagina - 1) * tamano).take(tamano).toList(),
      'total': 1001,
      'pagina': pagina,
      'tamano': tamano,
      'opciones': <String, dynamic>{},
    };
    if (tamano == 1000 && pagina == 1 && operacion == 'demo') {
      if (failExport) throw const MasivaError('Fallo de descarga simulado');
      await firstExport.future;
    }
    return result;
  }
}

Future<void> openSection(
  WidgetTester tester,
  double width,
  String section,
) async {
  if (width < 1080) {
    await tester.tap(find.byTooltip('Abrir menú'));
    await tester.pumpAndSettle();
  }
  final item =
      width < 1080
          ? find
              .descendant(of: find.byType(Drawer), matching: find.text(section))
              .first
          : find.text(section).first;
  await tester.ensureVisible(item);
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    final font =
        FontLoader('ConductorSans')
          ..addFont(rootBundle.load('assets/fonts/LiberationSans-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/LiberationSans-Bold.ttf'));
    await font.load();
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
    testWidgets(
      'Borradores se conservan sin aplicar al refrescar y paginar a $width',
      (tester) async {
        final repo = MasivaFixture(
          listadoMaestro: List.generate(
            61,
            (i) => {
              'lista': '$i',
              'ciudad': i.isEven ? 'Cali' : 'Bogota',
              'estado': 'POR EMPACAR',
            },
          ),
        );
        await mount(tester, Size(width, 1000), repo);
        await openSection(tester, width, 'Listado maestro');
        final search = find.byKey(const ValueKey('masiva-master-search'));
        final list = find.byKey(const ValueKey('masiva-master-list'));
        await tester.ensureVisible(search);
        await tester.enterText(search, 'Cali');
        await tester.enterText(list, '2');
        await tester.pump(const Duration(seconds: 30));
        await tester.pumpAndSettle();
        expect(repo.maestroConsultas.last['buscar'], '');
        expect(repo.maestroConsultas.last['filtros'], isEmpty);
        expect(tester.widget<TextField>(search).controller!.text, 'Cali');
        expect(tester.widget<TextField>(list).controller!.text, '2');
        final next = find.byTooltip('Página siguiente');
        await tester.ensureVisible(next);
        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(repo.maestroConsultas.last['pagina'], 2);
        expect(repo.maestroConsultas.last['buscar'], '');
        expect(repo.maestroConsultas.last['filtros'], isEmpty);
        expect(
          tester
              .widget<MasivaMaestroTabla>(find.byType(MasivaMaestroTabla))
              .filas
              .first['lista'],
          '30',
        );
        await tester.ensureVisible(list);
        await tester.tap(list);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(repo.maestroConsultas.last['buscar'], 'Cali');
        expect(repo.maestroConsultas.last['filtros'], {
          'lista': {'2'},
        });
        await tester.enterText(search, 'Bogota');
        await tester.enterText(list, '1');
        await tester.tap(find.byTooltip('Actualizar datos'));
        await tester.pumpAndSettle();
        expect(repo.maestroConsultas.last['buscar'], 'Cali');
        expect(repo.maestroConsultas.last['filtros'], {
          'lista': {'2'},
        });
        expect(tester.widget<TextField>(search).controller!.text, 'Bogota');
        expect(tester.widget<TextField>(list).controller!.text, '1');
        expect(repo.calls, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('Excel fija la operacion y bloquea teclado mientras descarga', (
    tester,
  ) async {
    final repo = TwoOperationsAudit();
    final picker = ExportAuditPicker();
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = ExportAuditPicker());
    await mount(tester, const Size(1440, 1000), repo);
    await openSection(tester, 1440, 'Listado maestro');
    final export = find.text('Descargar informe Excel');
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pump();
    expect(repo.maestroConsultas.where((q) => q['tamano'] == 1000).length, 1);
    final operation = tester.widget<DropdownButtonFormField<String>>(
      find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == 'Operación',
      ),
    );
    expect(operation.onChanged, isNull);
    var reached = false;
    for (var i = 0; i < 40; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 20));
      final context = FocusManager.instance.primaryFocus?.context;
      if (context
              ?.findAncestorWidgetOfExactType<
                DropdownButtonFormField<String>
              >() !=
          null) {
        reached = true;
        break;
      }
    }
    expect(
      reached,
      isFalse,
      reason: 'El foco del formulario queda excluido durante busy',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(
      repo.maestroConsultas.any((q) => q['operacion'] == 'other'),
      isFalse,
    );
    final readsBefore = repo.consultas.length;
    repo.firstExport.complete();
    await tester.pumpAndSettle();
    final exported =
        repo.maestroConsultas.where((q) => q['tamano'] == 1000).toList();
    expect(exported.map((q) => q['operacion']).toList(), ['demo', 'demo']);
    final sheet = xlsx.Excel.decodeBytes(picker.bytes!).tables['Masiva']!;
    final headers =
        sheet.rows.first.map((cell) => cell?.value.toString()).toList();
    final column = headers.indexOf('Cliente');
    final clients =
        sheet.rows.skip(1).map((r) => r[column]?.value.toString()).toList();
    expect(clients.length, 1001);
    expect(clients.toSet(), {'CLIENTE A'});
    expect(
      repo.consultas.length,
      readsBefore,
      reason: 'Descargar no vuelve a cargar datos ni catalogos',
    );
    expect(repo.calls, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Una descarga fallida desbloquea el formulario y permite reintentar sin recargar',
    (tester) async {
      final repo = TwoOperationsAudit()..failExport = true;
      repo.firstExport.complete();
      final picker = ExportAuditPicker();
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = ExportAuditPicker());
      await mount(tester, const Size(1440, 1000), repo);
      await openSection(tester, 1440, 'Listado maestro');
      final export = find.text('Descargar informe Excel');
      await tester.ensureVisible(export);
      final before = repo.consultas.length;
      await tester.tap(export);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Fallo de descarga simulado'), findsOneWidget);
      expect(picker.bytes, isNull);
      await tester.tap(find.text('Cerrar aviso'));
      await tester.pumpAndSettle();
      final operation = tester.widget<DropdownButtonFormField<String>>(
        find.byWidgetPredicate(
          (widget) =>
              widget is DropdownButtonFormField<String> &&
              widget.decoration.labelText == 'Operación',
        ),
      );
      expect(operation.onChanged, isNotNull);
      repo.failExport = false;
      await tester.ensureVisible(export);
      await tester.tap(export);
      await tester.pumpAndSettle();
      expect(picker.bytes, isNotNull);
      expect(repo.consultas.length, before);
      expect(repo.calls, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Cada seccion consulta solo los catalogos que utiliza', (
    tester,
  ) async {
    final repo = MasivaFixture();
    await mount(tester, const Size(1440, 1000), repo);
    expect(
      repo.consultas.where(
        (q) => q['vista'] == 'personal' || q['vista'] == 'empaques',
      ),
      isEmpty,
    );
    final sections = {
      'Listado maestro': {'personal'},
      'Base de datos maestra': <String>{},
      'Recepción': <String>{},
      'Conciliación': <String>{},
      'Listas y documentos': <String>{},
      'Indicadores': <String>{},
      'Auditoría': <String>{},
      'Validación': {'personal', 'empaques'},
      'Configuración': {'personal', 'empaques'},
    };
    for (final entry in sections.entries) {
      final before = repo.consultas.length;
      await openSection(tester, 1440, entry.key);
      final catalogs =
          repo.consultas
              .skip(before)
              .where(
                (q) => q['vista'] == 'personal' || q['vista'] == 'empaques',
              )
              .map((q) => q['vista'])
              .toSet();
      expect(catalogs, entry.value, reason: entry.key);
      expect(tester.takeException(), isNull, reason: entry.key);
    }
    expect(repo.calls, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
