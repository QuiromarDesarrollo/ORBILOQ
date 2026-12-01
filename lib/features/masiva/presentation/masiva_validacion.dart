part of 'masiva_page.dart';

extension _MasivaValidation on _MasivaPageState {
  void _focusDocumentWhenReady({bool preserveEditing = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _section != 3 ||
          _operationId == null ||
          _kit.isNotEmpty ||
          _loading ||
          _busy != null ||
          _dialog ||
          _cameraOpen ||
          _scanning ||
          _scanAlert ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final focused = FocusManager.instance.primaryFocus;
      // Do not interrupt a container edit begun while data was loading.
      if (preserveEditing &&
          focused != _personFocus &&
          focused != _scanFocus &&
          focused?.context?.findAncestorStateOfType<EditableTextState>() !=
              null) {
        return;
      }
      if (!_personFocus.hasPrimaryFocus) {
        _search.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _search.text.length,
        );
      }
      _personFocus.requestFocus();
    });
  }

  Future<void> _loadValidationKitPosition() async {
    final operation = _operationId;
    final kitId = _kit['id'];
    final list = '${_kit['lista'] ?? ''}';
    if (operation == null || kitId == null || list.isEmpty) return;
    final read = ++_validationListRead;
    try {
      final result = await _repo.consultarEmpaque(operation, list);
      final kits = filasMasiva(result['kits'])..sort(
        (a, b) => numeroMasiva(
          a['numero_persona'],
        ).compareTo(numeroMasiva(b['numero_persona'])),
      );
      final index = kits.indexWhere((row) => row['id'] == kitId);
      if (!mounted ||
          read != _validationListRead ||
          _operationId != operation ||
          _kit['id'] != kitId ||
          _kit['lista'] != list) {
        return;
      }
      var progress = 'Avance de lista no disponible';
      final validated = result['validados'];
      if (index >= 0 &&
          validated is num &&
          validated >= 0 &&
          validated <= kits.length &&
          kits[index]['estado'] is String) {
        final count =
            validated.toInt() + (kits[index]['estado'] == 'validado' ? 0 : 1);
        if (count <= kits.length) {
          progress =
              'Avance de lista: $count de ${kits.length} kits · '
              'Faltan: ${kits.length - count} (incluye actual)';
        }
      }
      _redraw(() {
        _validationKitPosition =
            index < 0
                ? 'Posición no disponible'
                : 'Kit ${index + 1} de ${kits.length}';
        _validationListProgress = progress;
      });
    } catch (_) {
      if (mounted &&
          read == _validationListRead &&
          _operationId == operation &&
          _kit['id'] == kitId &&
          _kit['lista'] == list) {
        _redraw(() {
          _validationKitPosition = 'Posición no disponible';
          _validationListProgress = 'Avance de lista no disponible';
        });
      }
    }
  }

  void _focusSku() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _kit.isNotEmpty &&
          !_dialog &&
          !_cameraOpen &&
          !_scanning &&
          !_scanAlert &&
          !_validationReadOnly &&
          (_kit['empacador_id'] != null || _validationPackerId != null)) {
        _scanFocus.requestFocus();
      }
    });
  }

  Future<void> _searchRecords() async {
    if (_scanning || _scanAlert || _busy != null) return;
    if (_section != 3) {
      _page = 1;
      await _load();
      return;
    }
    final query = _search.text.trim();
    if (query.isEmpty || _operationId == null) return;
    _closeValidation(focus: false);
    final operation = _operationId!;
    final serial = ++_epoch;
    _redraw(() => _loading = true);
    try {
      final result = await _repo.consultar(
        operacion: operation,
        vista: 'validacion_documento',
        buscar: query,
      );
      if (!mounted ||
          serial != _epoch ||
          operation != _operationId ||
          query != _search.text.trim()) {
        return;
      }
      final matches =
          filasMasiva(
            result['filas'],
          ).where((row) => '${row['cedula']}' == query).toList();
      _redraw(() {
        _loading = false;
        _error = null;
      });
      if (matches.length == 1 && numeroMasiva(result['total']) == 1) {
        await _openValidation(matches.single);
      } else {
        _redraw(
          () =>
              _scanFeedback =
                  matches.isEmpty
                      ? 'No se encontró el documento. Escanea o escribe la cédula completa.'
                      : 'El documento está duplicado en la base. Revisa la carga antes de validar.',
        );
        if (!_cameraOpen) _personFocus.requestFocus();
      }
    } catch (e) {
      if (mounted && serial == _epoch) {
        _redraw(() {
          _loading = false;
          _error = errorMasiva(e);
        });
      }
    }
  }

  Future<void> _openValidation(MasivaJson kit) async {
    if (_scanning || _scanAlert || _busy != null) return;
    _redraw(() {
      _kit = kit;
      _editingPackedKit = false;
      _validationKitPosition = null;
      _validationListProgress = null;
      _validationPackerId = kit['empacador_id']?.toString();
      if (kit['caja'] != null) {
        _packNumber.text = '${kit['caja']}';
        _packType = kit['empaque_id']?.toString();
      }
      _sku.clear();
      _lastScanSku = null;
      _scanFeedback = null;
    });
    _loadValidationKitPosition();
    if (_kitHasPackage) {
      if (!_cameraOpen) await _showPackedKitActions();
      return;
    }
    if (_validationPackerId == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_cameraOpen && _kit.isNotEmpty) {
          _validationPackerFocus.requestFocus();
        }
      });
    } else {
      _focusSku();
    }
  }

  Future<void> _showPackedKitActions() async {
    if (!mounted || !_kitHasPackage || _scanAlert) return;
    final kitId = _kit['id'];
    final operation = _operationId;
    var edit = false;
    _redraw(() => _scanAlert = true);
    _dialog = true;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await mostrarAvisoContenido(
        context,
        Text(
          '${_kit['nombre']} · Lista ${_kit['lista']}\nElige Ver para transferir el kit o cambiar el tipo de su contenedor. Elige Editar para modificar la validación.',
        ),
        tipo: TipoAviso.informacion,
        tituloPersonalizado: 'El kit ya está empacado',
        cerrarEtiqueta: 'Ver',
        accion: SnackBarAction(label: 'Editar', onPressed: () => edit = true),
        requiereConfirmacion: true,
        esperarCierreCompleto: true,
      );
    } finally {
      _dialog = false;
      _redraw(() => _scanAlert = false);
    }
    if (!mounted || _kit['id'] != kitId || _operationId != operation) return;
    if (edit) {
      await _reopen();
    } else {
      _redraw(
        () =>
            _scanFeedback =
                'Kit empacado · Puedes transferirlo a otro contenedor o cambiar el tipo de su contenedor.',
      );
    }
  }

  Future<void> _transferPackedKit() async {
    if (!_validationReadOnly || !_validationAvailable || _dialog) return;
    final operation = _operationId;
    final kitId = _kit['id'];
    final boxId = _kit['caja_id'];
    final list = _kit['lista']?.toString() ?? '';
    final current = numeroMasiva(_kit['caja']);
    if (operation == null || kitId == null || boxId == null || list.isEmpty) {
      await mostrarAviso(
        context,
        'Vuelve a consultar el kit para identificar su contenedor.',
        error: true,
      );
      return;
    }
    List<MasivaJson>? containers;
    await _work('Consultando contenedores…', () async {
      final result = await _repo.consultar(
        operacion: operation,
        vista: 'contenedores_lista',
        lista: list,
      );
      containers = filasMasiva(result['filas']);
    }, refresh: false);
    bool sameKit() =>
        _operationId == operation &&
        _kit['id'] == kitId &&
        _kit['caja_id'] == boxId &&
        _validationReadOnly;
    final rows = containers;
    if (!mounted || rows == null || !sameKit()) return;
    final byNumber = {for (final row in rows) numeroMasiva(row['numero']): row};
    if (byNumber[current]?['id'] != boxId) {
      await mostrarAviso(
        context,
        'El contenedor cambió. Vuelve a consultar el kit.',
        error: true,
      );
      return;
    }
    final details = [
      'Contenedores de la lista $list',
      for (final entry in byNumber.entries)
        '${entry.key} · ${textoEmpaque(entry.value['nombre'])}${entry.key == current ? ' (actual)' : ''}',
    ].join('\n');
    if (byNumber.length == 1) {
      await mostrarAviso(
        context,
        'Esta lista tiene un solo contenedor.\n$details',
      );
      return;
    }
    final selected = await _form(
      'Cambiar número de contenedor',
      'Contenedor actual: $current\nEscribe el número del contenedor al que quieres transferir este kit.',
      [
        _Field(
          'numero',
          'Número de contenedor de destino',
          number: true,
          validate: (value) {
            final number = int.tryParse(value);
            if (number == current) {
              return 'El kit ya está en este contenedor. Elige otro número.';
            }
            if (!byNumber.containsKey(number)) {
              return 'Ese número no existe en esta lista. Elige uno de los contenedores disponibles abajo.';
            }
            return null;
          },
        ),
      ],
      detail: details,
      submit: 'Transferir kit',
    );
    if (!mounted || selected == null || !sameKit()) return;
    final number = int.parse(selected['numero']!);
    final destination = byNumber[number]!;
    await _work('Transfiriendo el kit…', () async {
      await _repo.ejecutar('trasladar_kit_contenedor', {
        'operacion_id': operation,
        'kit_id': kitId,
        'caja_id': boxId,
        'caja_destino': number,
        'caja_destino_id': destination['id'],
        'request_id': MasivaRepository.requestId(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kit transferido al contenedor $number')),
        );
      }
    });
  }

  Future<void> _changeContainerType() async {
    if (!_validationReadOnly || !_validationAvailable || _dialog) return;
    final operation = _operationId;
    final kitId = _kit['id'];
    final boxId = _kit['caja_id'];
    final number = numeroMasiva(_kit['caja']);
    final original = _kit['empaque_id']?.toString();
    if (operation == null || kitId == null || boxId == null || number < 1) {
      await mostrarAviso(
        context,
        'Vuelve a consultar el kit para identificar su contenedor.',
        error: true,
      );
      return;
    }
    final current =
        _validationPackages.where((p) => p['id'] == original).firstOrNull;
    final currentName = textoEmpaque(
      current?['nombre'] ?? _kit['caja_nombre'] ?? 'Sin especificar',
    );
    final alternatives = [
      if (original != null) (original, '$currentName (actual)'),
      for (final p in _packages)
        if (p['id'] != null &&
            p['id'] != original &&
            p['activo'] != false &&
            p['peso_lleno'] != null)
          ('${p['id']}', textoEmpaque(p['nombre'])),
    ];
    if (alternatives.isEmpty) {
      await mostrarAviso(
        context,
        'No hay otro tipo de empaque disponible para este contenedor.',
      );
      return;
    }
    final selected = await _form(
      'Cambiar tipo de empaque',
      'Lista ${_kit['lista']} · Contenedor $number\nTipo actual: $currentName\nEl nuevo tipo se aplicará a todos los kits de este contenedor.',
      [
        _Field(
          'empaque_id',
          'Nuevo tipo de empaque',
          options: alternatives,
          validate:
              (id) =>
                  id == original
                      ? 'Selecciona un tipo de empaque diferente al actual.'
                      : null,
        ),
      ],
      submit: 'Aplicar a todos los kits',
    );
    if (selected == null ||
        !mounted ||
        _operationId != operation ||
        _kit['id'] != kitId ||
        !_validationReadOnly) {
      return;
    }
    await _work('Actualizando el contenedor…', () async {
      final result = await _repo.ejecutar('cambiar_tipo_contenedor', {
        'operacion_id': operation,
        'kit_id': kitId,
        'caja_id': boxId,
        'caja': number,
        'empaque_anterior_id': original,
        'empaque_id': selected['empaque_id'],
        'request_id': MasivaRepository.requestId(),
      });
      if (!mounted) return;
      final count = numeroMasiva(result['kits_afectados']);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Contenedor $number actualizado · $count ${count == 1 ? 'kit' : 'kits'}',
          ),
        ),
      );
    });
  }

  void _closeValidation({bool focus = true}) {
    if (_scanning || _scanAlert || _busy != null) return;
    ++_validationListRead;
    _redraw(() {
      _kit = {};
      _validationKitPosition = null;
      _validationListProgress = null;
      _editingPackedKit = false;
      _validationPackerId = null;
      _sku.clear();
      _lastScanSku = null;
      _scanFeedback = null;
    });
    if (focus) _focusDocumentWhenReady(preserveEditing: false);
  }

  Future<void> _refreshValidation(String kitId, String operation) async {
    final fresh = await _repo.consultar(
      operacion: operation,
      vista: 'kits',
      buscar: kitId,
    );
    final row =
        filasMasiva(fresh['filas']).where((r) => r['id'] == kitId).firstOrNull;
    if (row == null) {
      throw const MasivaError(
        'No se pudo actualizar el kit. Consulta nuevamente el documento antes de continuar.',
      );
    }
    if (mounted && _kit['id'] == kitId && _operationId == operation) {
      _redraw(() {
        _kit = row;
        _data = {
          ..._data,
          'filas': [for (final r in _rows) r['id'] == kitId ? row : r],
        };
        _updated = DateTime.now();
      });
      unawaited(_loadValidationKitPosition());
    }
  }

  Future<void> _rejectScan(String sku, {MasivaJson? article}) async {
    final waiting = _scanQueue.length;
    _scanQueue.clear();
    _sku.clear();
    _redraw(() => _scanAlert = true);
    _dialog = true;
    try {
      // Disable the scan field before the modal acquires focus. Otherwise its
      // rebuild can unfocus the newly opened alert and restore the page scope.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await mostrarAvisoContenido(
        context,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'SKU: $sku',
              style: const TextStyle(fontWeight: FontWeight.w800, color: _ink),
            ),
            const SizedBox(height: 8),
            if (article == null) ...[
              Text('Este código no pertenece al kit de ${_kit['nombre']}.'),
              const SizedBox(height: 12),
              const Text(
                'Revisa el empaque y retira esta prenda antes de continuar.',
              ),
            ] else ...[
              Text('${article['descripcion']}'),
              const SizedBox(height: 8),
              Text(
                'Requeridas: ${article['cantidad']} · Ya validadas: ${article['validado']}',
              ),
              const SizedBox(height: 12),
              const Text(
                'Retira la unidad adicional y devuélvela al lote. Esta lectura no se sumó al kit.',
              ),
            ],
            if (waiting > 0) ...[
              const SizedBox(height: 12),
              Text(
                'Se detuvieron $waiting lecturas posteriores. Vuelve a escanear esas prendas después de retirar la incorrecta.',
              ),
            ],
          ],
        ),
        tipo: article == null ? TipoAviso.error : TipoAviso.advertencia,
        tituloPersonalizado:
            article == null ? 'Código incorrecto' : 'Unidad excedente',
        cerrarEtiqueta: 'Prenda retirada · continuar',
        requiereConfirmacion: true,
        esperarCierreCompleto: true,
      );
    } finally {
      _dialog = false;
      _redraw(() => _scanAlert = false);
      if (mounted) _focusSku();
    }
  }

  Future<void> _validate() async {
    final code = _sku.text.trim();
    if (code.isEmpty ||
        _kit.isEmpty ||
        _validationReadOnly ||
        (!_editable && !_scanning) ||
        _scanAlert ||
        (_kit['empacador_id'] == null && _validationPackerId == null)) {
      return;
    }
    _sku.clear();
    _scanQueue.add(code);
    if (_scanning) return;
    final kitId = '${_kit['id']}';
    final operation = _operationId!;
    ++_epoch; // Discard older periodic reads while validating.
    _redraw(() {
      _scanning = true;
      _scanFeedback = null;
    });
    try {
      while (mounted && _scanQueue.isNotEmpty) {
        final sku = _scanQueue.removeAt(0);
        final article =
            filasMasiva(
              _kit['articulos'],
            ).where((a) => a['sku'] == sku).firstOrNull;
        if (article == null ||
            numeroMasiva(article['validado']) >=
                numeroMasiva(article['cantidad'])) {
          await _rejectScan(sku, article: article);
          break;
        }
        try {
          await _repo.ejecutar('validar', {
            'operacion_id': operation,
            'kit_id': kitId,
            'sku': sku,
            if (_kit['empacador_id'] == null)
              'empacador_id': _validationPackerId,
            'request_id': MasivaRepository.requestId(),
          });
          // Only confirmed server values are displayed; no optimistic stock changes.
          await _refreshValidation(kitId, operation);
          _redraw(() {
            _lastScanSku = sku;
            _scanFeedback = '$sku · 1 unidad validada';
          });
        } catch (e) {
          // This confirmed business rejection rolls back the server write. It
          // must not become a page error, which disables the entire workspace.
          if (e is PostgrestException &&
              e.code == 'P0001' &&
              e.message.trim() ==
                  'No hay inventario recibido suficiente para este SKU') {
            final pending = _scanQueue.length;
            _scanQueue.clear();
            _sku.clear();
            _redraw(() {
              _lastScanSku = null;
              _scanFeedback =
                  'SKU $sku · Sin inventario recibido disponible. No se registró esta unidad.'
                  '${pending > 0 ? ' Repite las $pending lecturas posteriores.' : ''}';
            });
            break;
          }
          MasivaJson detail = {};
          if (e is PostgrestException && e.details != null) {
            try {
              final raw = e.details;
              detail = mapaMasiva(raw is String ? jsonDecode(raw) : raw);
            } catch (_) {
              /* A plain business error has no structured detail. */
            }
          }
          if (['sku_incorrecto', 'unidad_excedente'].contains(detail['tipo'])) {
            await _rejectScan(
              sku,
              article: detail['tipo'] == 'unidad_excedente' ? detail : null,
            );
            try {
              await _refreshValidation(kitId, operation);
            } catch (_) {
              // The write was rejected, not left unconfirmed. A failed follow-up
              // read must not disable the entire validation workspace.
              if (mounted && _kit['id'] == kitId && _operationId == operation) {
                _redraw(() {
                  if (detail['tipo'] == 'unidad_excedente' &&
                      detail['sku'] == sku &&
                      detail['validado'] is num) {
                    _kit = {
                      ..._kit,
                      'articulos': [
                        for (final row in filasMasiva(_kit['articulos']))
                          if (row['sku'] == sku)
                            {...row, 'validado': detail['validado']}
                          else
                            row,
                      ],
                    };
                  }
                  _lastScanSku = null;
                  _scanFeedback =
                      'SKU $sku · Lectura rechazada; no se registró esta unidad. '
                      'No se pudo actualizar el detalle del kit. Puedes continuar '
                      'escaneando; cada lectura se comprueba en el servidor.';
                });
              }
            }
          } else {
            final pending = _scanQueue.length;
            _scanQueue.clear();
            _sku.clear();
            _redraw(() {
              _scanAlert = true;
              _error = errorMasiva(e);
            });
            _dialog = true;
            await WidgetsBinding.instance.endOfFrame;
            if (mounted) {
              await mostrarAvisoContenido(
                context,
                Text(
                  '${errorMasiva(e)}${pending > 0 ? '\nSe detuvieron $pending lecturas posteriores; deberán escanearse de nuevo.' : ''}',
                ),
                error: true,
                requiereConfirmacion: true,
                esperarCierreCompleto: true,
              );
            }
            _dialog = false;
            _redraw(() => _scanAlert = false);
          }
          break;
        }
      }
    } finally {
      _scanQueue.clear();
      _redraw(() => _scanning = false);
      if (mounted) _focusSku();
    }
  }

  Future<void> _resetValidation() async {
    if (!_editable || _scanning || _kit.isEmpty || _validationReadOnly) return;
    final kitId = _kit['id'];
    final quantities = [
      for (final item in filasMasiva(_kit['articulos']))
        {'articulo_id': item['id'], 'validado': numeroMasiva(item['validado'])},
    ];
    final v = await _form(
      'Reiniciar validación',
      'Se devolverán al inventario las prendas validadas de este kit para contarlas otra vez. Se conservan el empacador, el empaque y la auditoría. Si otra persona modifica el kit mientras confirmas, deberás actualizarlo.',
      [const _Field('motivo', 'Motivo del reinicio', multiline: true)],
      submit: 'Reiniciar validación',
    );
    if (v == null || !mounted) return;
    await _execute('reiniciar_validacion', {
      'kit_id': kitId,
      'cantidades': quantities,
      'motivo': v['motivo'],
      'request_id': MasivaRepository.requestId(),
    }, label: 'Reiniciando la validación y devolviendo las prendas…');
    if (mounted) _focusSku();
  }

  Future<void> _pack() async {
    if (!_editable || _scanning || _kit.isEmpty || _validationReadOnly) return;
    final items = filasMasiva(_kit['articulos']);
    final done = items.fold<int>(0, (n, a) => n + numeroMasiva(a['validado']));
    if (done == 0) return;
    final missing =
        items
            .where(
              (a) => numeroMasiva(a['validado']) < numeroMasiva(a['cantidad']),
            )
            .toList();
    if (missing.isNotEmpty) {
      _dialog = true;
      final accepted = await confirmarAviso(
        context,
        'Faltan prendas por validar:\n${missing.map((a) => "${a['sku']} · ${a['descripcion']}: faltan ${numeroMasiva(a['cantidad']) - numeroMasiva(a['validado'])}").join('\n')}\n\nPuedes agregarlas después al mismo empaque.',
        titulo: 'Kit incompleto',
        confirmar: 'Empacar parcial',
        cancelar: 'Seguir validando',
      );
      _dialog = false;
      if (!accepted || !mounted) {
        if (mounted) _focusSku();
        return;
      }
    }
    final packages = _validationPackages;
    if (packages.isEmpty) {
      await mostrarAviso(
        context,
        'Crea primero el catálogo de empaques en Configuración.',
      );
      return;
    }
    final number = int.tryParse(_packNumber.text.trim());
    if (number == null ||
        number <= 0 ||
        !packages.any((p) => '${p['id']}' == _packType)) {
      await mostrarAviso(
        context,
        'Selecciona el tipo de empaque e indica un número de contenedor mayor que cero.',
      );
      return;
    }
    var saved = false;
    await _work('Guardando el empaque del kit…', () async {
      await _repo.ejecutar('embalar', {
        'operacion_id': _operationId,
        'kit_id': _kit['id'],
        'caja': number,
        'empaque_id': _packType,
      });
      saved = true;
    });
    if (saved && mounted) {
      _closeValidation();
      _search.clear();
      _redraw(
        () =>
            _scanFeedback =
                'Empaque guardado. Escanea el documento del siguiente kit.',
      );
    }
  }
}
