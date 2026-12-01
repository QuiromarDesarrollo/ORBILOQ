import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/responsive_row.dart';
import '../../../shared/widgets/wms_dialog.dart';
import '../../../shared/widgets/wms_loader.dart';
import '../masiva_repository.dart';
import 'masiva_empacador_dialog.dart';

/// Registro de armado separado de la validación de prendas y del cronómetro.
/// El servidor vuelve a comprobar alcance, propietario y estado al guardar.
class MasivaRegistrarEmpaqueDialog extends StatefulWidget {
  const MasivaRegistrarEmpaqueDialog({
    super.key,
    required this.people,
    required this.consultar,
    required this.registrar,
    this.initialLista = '',
    this.agregarEmpacador,
  });

  final List<MasivaJson> people;
  final Future<MasivaJson> Function(String nombre)? agregarEmpacador;
  final String initialLista;
  final Future<MasivaJson> Function(String lista) consultar;
  final Future<MasivaJson> Function(MasivaJson datos) registrar;

  @override
  State<MasivaRegistrarEmpaqueDialog> createState() => _EmpaqueState();
}

class _EmpaqueState extends State<MasivaRegistrarEmpaqueDialog> {
  late final _lista = TextEditingController(text: widget.initialLista);
  final _desde = TextEditingController();
  final _hasta = TextEditingController();
  MasivaJson? _data;
  String? _person;
  Map<String, String> _assignedPeople = {};
  late final List<MasivaJson> _people = [...widget.people];
  String? _assignment;
  String _scope = 'todos';
  String _action = 'iniciar';
  static const _newAssignment = 'sin-iniciar';
  static const _actionLabels = {
    'registrar': 'Registrar kits terminados',
    'iniciar': 'Iniciar tiempo de empaque',
    'pausar': 'Pausar tiempo',
    'continuar': 'Continuar tiempo',
  };
  bool _loading = false;
  bool _saving = false;
  bool _changed = false;
  String? _confirmedOwnership;
  bool get _wholeRegistration => _action == 'registrar' && _scope == 'todos';
  List<MasivaJson> get _expectedKits => [
    for (final k in _kits)
      {
        for (final key in ['id', 'empacador_id', 'asignacion_id', 'armado'])
          key: k[key],
      },
  ];
  String get _ownershipFingerprint => jsonEncode([_person, _expectedKits]);
  String? _error;
  String? _message;
  String? _payloadFingerprint;
  String? _request;
  bool get _busy => _loading || _saving;

  Future<void> _addPerson() async {
    if (_busy || widget.agregarEmpacador == null) return;
    final person = await showWmsDialog<MasivaJson>(
      context,
      (_) => MasivaEmpacadorDialog(guardar: widget.agregarEmpacador!),
    );
    if (person == null || !mounted) return;
    setState(() {
      if (!_people.any((p) => p['id'] == person['id'])) _people.add(person);
      _person = '${person['id']}';
      _assignment = null;
      _confirmedOwnership = null;
      _error = null;
      _syncFlow(resetAssignment: true, resetAction: true);
    });
  }

  bool get _existing => _action == 'pausar' || _action == 'continuar';
  List<MasivaJson> get _kits => filasMasiva(_data?['kits']);
  List<MasivaJson> get _assignments =>
      filasMasiva(_data?['asignaciones'])
          .where(
            (a) =>
                '${a['empacador_id']}' == _person &&
                const [
                  'en_curso',
                  'pausado',
                  'pendiente',
                ].contains(a['estado']),
          )
          .toList();

  bool _hasValue(dynamic value) => value != null && '$value'.isNotEmpty;
  bool get _hasHistory =>
      filasMasiva(_data?['asignaciones']).isNotEmpty ||
      _kits.any(
        (k) =>
            _armed(k) ||
            _hasValue(k['empacador_id']) ||
            _hasValue(k['asignacion_id']),
      );
  MasivaJson? get _currentAssignment =>
      _assignments.where((a) => '${a['id']}' == _assignment).firstOrNull;
  bool get _canChooseNewAssignment =>
      !_assignments.any((a) => a['estado'] == 'en_curso') &&
      _kits.any(
        (k) => !_armed(k) && _mineOrFree(k) && !_hasValue(k['asignacion_id']),
      );
  bool get _canStartScope =>
      _scopeKits.isNotEmpty &&
      _scopeKits.every(
        (k) => !_armed(k) && _mineOrFree(k) && !_hasValue(k['asignacion_id']),
      ) &&
      !_assignments.any((a) => a['estado'] == 'en_curso');
  List<String> get _availableActions {
    if (_data == null || (_person == null && _hasHistory)) return [];
    if (_assignment == _newAssignment) return ['iniciar'];
    final state = _currentAssignment?['estado'];
    if (state == 'en_curso') return ['pausar', 'registrar'];
    if (state == 'pausado' || state == 'pendiente') return ['continuar'];
    if (_assignments.isNotEmpty) return [];
    if (!_hasHistory) return ['iniciar'];
    return ['registrar', if (_canStartScope) 'iniciar'];
  }

  void _syncFlow({bool resetAssignment = false, bool resetAction = false}) {
    if (resetAssignment ||
        (_assignment != _newAssignment &&
            !_assignments.any((a) => '${a['id']}' == _assignment))) {
      final running =
          _assignments.where((a) => a['estado'] == 'en_curso').toList();
      _assignment =
          _assignments.length == 1
              ? '${_assignments.single['id']}'
              : running.length == 1
              ? '${running.single['id']}'
              : null;
    }
    if (_assignment == _newAssignment && !_canChooseNewAssignment) {
      _assignment = null;
    }
    final actions = _availableActions;
    if (actions.isNotEmpty && (resetAction || !actions.contains(_action))) {
      _action = actions.first;
    }
  }

  void _acceptData(MasivaJson data, {bool resetPerson = false}) {
    _data = data;
    _confirmedOwnership = null;
    final activeNames = {
      for (final p in _people) '${p['id']}': '${p['nombre']}',
    };
    final assigned = <String, String>{};
    for (final kit in _kits) {
      final id = kit['empacador_id']?.toString();
      if (id != null && id.isNotEmpty) {
        assigned[id] =
            activeNames[id] ??
            kit['empacador']?.toString() ??
            'Empacador sin nombre';
      }
    }
    for (final a in filasMasiva(data['asignaciones'])) {
      final id = a['empacador_id']?.toString();
      if (id != null &&
          id.isNotEmpty &&
          const ['en_curso', 'pausado', 'pendiente'].contains(a['estado'])) {
        assigned.putIfAbsent(
          id,
          () => activeNames[id] ?? 'Empacador sin nombre',
        );
      }
    }
    _assignedPeople = assigned;
    if (resetPerson) {
      _person =
          assigned.keys.where(activeNames.containsKey).firstOrNull ??
          assigned.keys.firstOrNull;
    }
    _syncFlow(resetAssignment: true, resetAction: true);
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialLista.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  @override
  void dispose() {
    _lista.dispose();
    _desde.dispose();
    _hasta.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy || _lista.text.trim().isEmpty) return;
    final list = _lista.text.trim();
    setState(() {
      _loading = true;
      _error = null;
      _data = null;
      _assignment = null;
      _confirmedOwnership = null;
    });
    try {
      final data = await widget.consultar(list);
      if (!mounted) return;
      setState(() => _acceptData(data, resetPerson: true));
    } catch (e) {
      if (mounted) setState(() => _error = errorMasiva(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _armed(MasivaJson kit) =>
      kit['armado'] != null &&
      kit['armado'] != false &&
      '${kit['armado']}'.isNotEmpty;
  bool _mineOrFree(MasivaJson kit) =>
      kit['empacador_id'] == null ||
      '${kit['empacador_id']}'.isEmpty ||
      '${kit['empacador_id']}' == _person;

  List<MasivaJson> get _selected {
    if (_existing) {
      return _kits
          .where((k) => '${k['asignacion_id']}' == _assignment)
          .toList();
    }
    return _scopeKits;
  }

  List<MasivaJson> get _scopeKits {
    if (_scope == 'pendientes') {
      return _kits.where((k) => !_armed(k) && _mineOrFree(k)).toList();
    }
    if (_scope == 'rango') {
      final start = int.tryParse(_desde.text);
      final end = int.tryParse(_hasta.text);
      if (start == null || end == null || start > end) return [];
      return _kits
          .where(
            (k) =>
                numeroMasiva(k['numero_persona']) >= start &&
                numeroMasiva(k['numero_persona']) <= end,
          )
          .toList();
    }
    return _kits;
  }

  String? get _conflict {
    if (_data == null) return 'Consulta una lista antes de registrar.';
    if (_person == null) return 'Selecciona al empacador.';
    if (!_people.any((p) => '${p['id']}' == _person)) {
      return 'Selecciona un empacador activo para registrar.';
    }
    if (_availableActions.isEmpty) {
      return 'Selecciona la asignación que quieres registrar.';
    }
    if (!_availableActions.contains(_action)) {
      return 'Consulta nuevamente el estado de la lista.';
    }
    if (_existing) {
      if (_assignment == null) {
        return 'Selecciona una asignación del empacador.';
      }
      final assignment =
          _assignments.where((a) => '${a['id']}' == _assignment).firstOrNull;
      if (assignment == null) return 'La asignación ya no está disponible.';
      if (_action == 'pausar' && assignment['estado'] != 'en_curso') {
        return 'Solo puedes pausar una asignación en curso.';
      }
      if (_action == 'continuar' && assignment['estado'] == 'en_curso') {
        return 'La asignación ya está en curso.';
      }
      return null;
    }
    if (_scope == 'rango') {
      final start = int.tryParse(_desde.text);
      final end = int.tryParse(_hasta.text);
      if (start == null || end == null || start <= 0 || start > end) {
        return 'Indica un rango válido de números de persona, desde el menor hasta el mayor.';
      }
    }
    if (_scope == 'rango' &&
        (!_kits.any(
              (k) =>
                  numeroMasiva(k['numero_persona']) ==
                  int.tryParse(_desde.text),
            ) ||
            !_kits.any(
              (k) =>
                  numeroMasiva(k['numero_persona']) ==
                  int.tryParse(_hasta.text),
            ))) {
      return 'Los extremos del rango deben corresponder a personas de esta lista.';
    }
    if (_selected.isEmpty) return 'No hay kits disponibles para este alcance.';
    if (_wholeRegistration) {
      if (_selected.any((k) => !_mineOrFree(k)) &&
          _confirmedOwnership != _ownershipFingerprint) {
        return 'Hay kits de otro empacador. Confirma el responsable de toda la lista antes de guardar.';
      }
      return null;
    }
    if (_selected.any(_armed)) {
      return 'El alcance incluye kits ya terminados. Usa Solo pendientes o ajusta el rango.';
    }
    if (_selected.any((k) => !_mineOrFree(k))) {
      return 'El alcance incluye kits de otro empacador. Ajusta el rango o usa Solo pendientes.';
    }
    if (_action == 'iniciar' &&
        _selected.any((k) => _hasValue(k['asignacion_id']))) {
      return 'Este alcance tiene kits con tiempo registrado. Selecciona su asignación o un rango de kits sin iniciar.';
    }
    return null;
  }

  Future<void> _save() async {
    if (_busy) return;
    final problem = _conflict;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final payload = <String, dynamic>{
      'lista': '${_data!['lista'] ?? _lista.text.trim()}',
      'empacador_id': _person,
      'accion': _action,
      if (_existing) 'asignacion_id': _assignment,
      if (!_existing) 'alcance': _scope,
      if (_wholeRegistration) 'kits_esperados': _expectedKits,
      if (_wholeRegistration) 'confirmar_responsable': true,
      if (!_existing && _scope == 'rango') 'desde': int.parse(_desde.text),
      if (!_existing && _scope == 'rango') 'hasta': int.parse(_hasta.text),
    };
    final fingerprint = jsonEncode(payload);
    if (fingerprint != _payloadFingerprint) {
      _payloadFingerprint = fingerprint;
      _request = MasivaRepository.requestId();
    }
    setState(() {
      _saving = true;
      _error = null;
      _message = null;
    });
    try {
      final result = await widget.registrar({
        ...payload,
        'request_id': _request,
      });
      if (!mounted) return;
      setState(() {
        _changed = true;
        _message =
            _action == 'registrar'
                ? '${numeroMasiva(result['kits'])} de ${numeroMasiva(result['total_lista'])} kits registrados en esta operación. '
                    '${result['nuevos'] == null ? '' : '${numeroMasiva(result['nuevos'])} nuevos; los demás conservan su fecha. '}'
                    '${_wholeRegistration ? 'Toda la lista quedó a nombre del empacador seleccionado.' : 'Los kits fuera del alcance conservan su responsable.'}'
                : _action == 'pausar'
                ? 'Tiempo pausado. El tiempo acumulado se conserva.'
                : 'Tiempo de empaque en curso.';
        _payloadFingerprint = null;
        _request = null;
        _assignment = null;
        _data = null;
      });
      // No vuelve a enviar la escritura si falla la lectura posterior.
      final data = await widget.consultar(_lista.text.trim());
      if (mounted) setState(() => _acceptData(data));
    } catch (e) {
      if (mounted) setState(() => _error = errorMasiva(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _input(String label) =>
      InputDecoration(labelText: label, border: const OutlineInputBorder());
  Widget _box(Widget child) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.slate50,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final conflict = _conflict;
    return PopScope(
      canPop: !_busy,
      child: WmsDialogShell(
        title: 'Registrar empaque',
        subtitle: 'Lista completa, rango de personas o kits pendientes',
        icon: Icons.inventory_2_outlined,
        iconColor: AppColors.petroleo,
        compactHeader: true,
        maxWidth: 850,
        expand: true,
        canClose: !_busy,
        onClose: () => Navigator.of(context).pop(_changed),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: AppColors.alertRed),
                  ),
                ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _message!,
                    style: const TextStyle(
                      color: AppColors.actionGreen,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ResponsiveRow(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('empaque-lista'),
                      controller: _lista,
                      enabled: !_busy,
                      decoration: _input('Lista de empaque'),
                      onChanged:
                          (_) => setState(() {
                            _data = null;
                            _assignment = null;
                            _confirmedOwnership = null;
                            _message = null;
                          }),
                      onSubmitted: (_) => _load(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _load,
                    icon: const Icon(Icons.search),
                    label: const Text('Consultar lista'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_loading) const Center(child: WmsLoader()),
              if (_data != null) ...[
                _box(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 24,
                        runSpacing: 8,
                        children: [
                          Text(
                            'Total: ${_data!['total'] ?? _kits.length} kits',
                          ),
                          Text('Terminados: ${_data!['terminados'] ?? 0}'),
                          Text('Pendientes: ${_data!['pendientes'] ?? 0}'),
                        ],
                      ),
                      if (_assignedPeople.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Column(
                            key: const ValueKey('empaque-asignados'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Empacadores asignados',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              for (final name in _assignedPeople.values)
                                Text(name),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                KeyedSubtree(
                  key: const ValueKey('empaque-persona'),
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('empaque-persona-$_person'),
                    initialValue: _person,
                    isExpanded: true,
                    decoration: _input('Empacador'),
                    hint: const Text('Pendiente por asignar'),
                    items: [
                      if (_person != null &&
                          !_people.any((p) => '${p['id']}' == _person))
                        DropdownMenuItem(
                          value: _person,
                          enabled: false,
                          child: Text(
                            _assignedPeople[_person] ?? 'Empacador sin nombre',
                          ),
                        ),
                      for (final p in _people)
                        DropdownMenuItem(
                          value: '${p['id']}',
                          child: Text(
                            '${p['nombre']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged:
                        _busy
                            ? null
                            : (v) => setState(() {
                              _person = v;
                              _assignment = null;
                              _confirmedOwnership = null;
                              _error = null;
                              _syncFlow(
                                resetAssignment: true,
                                resetAction: true,
                              );
                            }),
                  ),
                ),
                if (widget.agregarEmpacador != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _busy ? null : _addPerson,
                      icon: const Icon(Icons.person_add_alt_1, size: 18),
                      label: const Text('Agregar empacador'),
                    ),
                  ),
                if (_people.isEmpty && widget.agregarEmpacador == null)
                  const Text(
                    'Pide al administrador que agregue los nombres de los empacadores.',
                  ),
                const SizedBox(height: 14),
                if (_assignments.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    key: ValueKey('empaque-asignacion-$_person-$_assignment'),
                    initialValue: _assignment,
                    isExpanded: true,
                    decoration: _input('Asignación del empacador'),
                    items: [
                      for (final a in _assignments)
                        DropdownMenuItem(
                          value: '${a['id']}',
                          child: Text(
                            '${a['desde'] ?? 'Inicio'}–${a['hasta'] ?? 'Fin'} · ${a['estado'] == 'en_curso'
                                ? 'En curso'
                                : a['estado'] == 'pausado'
                                ? 'En pausa'
                                : 'Pendiente de iniciar'} · ${numeroMasiva(a['segundos'])} s',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      if (_canChooseNewAssignment)
                        const DropdownMenuItem(
                          value: _newAssignment,
                          child: Text('Kits sin iniciar · nuevo rango'),
                        ),
                    ],
                    onChanged:
                        _busy
                            ? null
                            : (v) => setState(() {
                              _assignment = v;
                              _confirmedOwnership = null;
                              _error = null;
                              if (v == _newAssignment) {
                                _scope = 'rango';
                                _desde.clear();
                                _hasta.clear();
                              }
                              _syncFlow(resetAction: true);
                            }),
                  ),
                  const SizedBox(height: 14),
                ],
                if (_availableActions.isNotEmpty)
                  KeyedSubtree(
                    key: const ValueKey('empaque-accion'),
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(
                        'empaque-accion-$_action-${_availableActions.join('-')}',
                      ),
                      initialValue: _action,
                      decoration: _input('Qué quieres registrar'),
                      isExpanded: true,
                      items: [
                        for (final action in _availableActions)
                          DropdownMenuItem(
                            value: action,
                            child: Text(_actionLabels[action]!),
                          ),
                      ],
                      onChanged:
                          _busy
                              ? null
                              : (v) => setState(() {
                                _action = v!;
                                _confirmedOwnership = null;
                                _error = null;
                              }),
                    ),
                  ),
                const SizedBox(height: 14),
                if (!_existing && _availableActions.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    key: const ValueKey('empaque-alcance'),
                    initialValue: _scope,
                    isExpanded: true,
                    decoration: _input('Alcance'),
                    items: const [
                      DropdownMenuItem(
                        value: 'todos',
                        child: Text('Toda la lista'),
                      ),
                      DropdownMenuItem(
                        value: 'rango',
                        child: Text('Parcial · rango de personas'),
                      ),
                      DropdownMenuItem(
                        value: 'pendientes',
                        child: Text('Solo pendientes'),
                      ),
                    ],
                    onChanged:
                        _busy
                            ? null
                            : (v) => setState(() {
                              _scope = v!;
                              _confirmedOwnership = null;
                              _error = null;
                              _syncFlow();
                            }),
                  ),
                  if (_scope == 'rango') ...[
                    const SizedBox(height: 14),
                    ResponsiveRow(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('empaque-desde'),
                            controller: _desde,
                            enabled: !_busy,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: _input('Desde número de persona'),
                            onChanged:
                                (_) => setState(() {
                                  _confirmedOwnership = null;
                                  _syncFlow();
                                }),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            key: const ValueKey('empaque-hasta'),
                            controller: _hasta,
                            enabled: !_busy,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: _input('Hasta número de persona'),
                            onChanged:
                                (_) => setState(() {
                                  _confirmedOwnership = null;
                                  _syncFlow();
                                }),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    _scope == 'pendientes'
                        ? 'Incluye únicamente kits sin terminar, libres o asignados a este empacador. Conserva lo ya registrado.'
                        : _wholeRegistration
                        ? 'Toda la lista quedará a nombre del empacador seleccionado. Los kits ya terminados conservan su fecha y sus validaciones.'
                        : 'Los kits terminados o de otro empacador no se sobrescriben.',
                    style: const TextStyle(
                      color: AppColors.slate600,
                      fontSize: 12,
                    ),
                  ),
                  if (_wholeRegistration &&
                      _person != null &&
                      _kits.any((k) => !_mineOrFree(k)))
                    CheckboxListTile(
                      key: const ValueKey('empaque-confirmar-responsable'),
                      contentPadding: EdgeInsets.zero,
                      value: _confirmedOwnership == _ownershipFingerprint,
                      onChanged:
                          _busy
                              ? null
                              : (v) => setState(() {
                                _confirmedOwnership =
                                    v == true ? _ownershipFingerprint : null;
                              }),
                      title: Text(
                        'Confirmo que los ${_kits.length} kits fueron empacados por ${_people.where((p) => p['id'] == _person).firstOrNull?['nombre'] ?? ''}.',
                      ),
                      subtitle: const Text(
                        'Se corregirán los responsables anteriores y se conservará el historial.',
                      ),
                    ),
                ],
                const SizedBox(height: 14),
                Text(
                  '${selected.length} kits en el alcance seleccionado',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (selected.isNotEmpty)
                  SizedBox(
                    height: selected.length < 4 ? selected.length * 64.0 : 220,
                    child: ListView.builder(
                      itemCount: selected.length,
                      itemExtent: 64,
                      itemBuilder: (_, i) {
                        final k = selected[i];
                        return ListTile(
                          dense: true,
                          title: Text(
                            'Persona ${k['numero_persona']} · ${k['nombre']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${_armed(k) ? 'Terminado' : 'Pendiente'} · ${k['empacador'] ?? 'Sin asignar'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          leading: Icon(
                            _armed(k)
                                ? Icons.check_circle_outline
                                : Icons.inventory_2_outlined,
                            color:
                                _armed(k)
                                    ? AppColors.actionGreen
                                    : AppColors.petroleo,
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                if (conflict != null)
                  _box(
                    Text(
                      conflict,
                      style: const TextStyle(color: AppColors.amberChip),
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  _action == 'registrar'
                      ? 'Este registro no inventa una duración: conserva los tiempos reales existentes y pausa el tramo en curso que corresponda.'
                      : 'El cronómetro conserva el tiempo acumulado. Las pausas no cuentan.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.slate600,
                  ),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: _busy || conflict != null ? null : _save,
                    icon:
                        _saving
                            ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: WmsLoader(strokeWidth: 2),
                            )
                            : const Icon(Icons.check_circle_outline),
                    label: Text(
                      _saving
                          ? 'Guardando…'
                          : _action == 'registrar'
                          ? 'Registrar terminados'
                          : _action == 'pausar'
                          ? 'Pausar'
                          : _action == 'continuar'
                          ? 'Continuar'
                          : 'Iniciar empaque',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
