import 'package:flutter/material.dart';

import '../../../shared/widgets/wms_alert.dart';
import '../masiva_documentos.dart';

Future<VistaPdfMasiva?> seleccionarVistaPdfMasiva(
  BuildContext context, {
  required bool esLista,
}) async {
  VistaPdfMasiva? seleccion;
  await mostrarAvisoContenido(
    context,
    Builder(
      builder: (dialogContext) {
        void elegir(VistaPdfMasiva vista) {
          seleccion = vista;
          Navigator.of(dialogContext).pop();
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              esLista
                  ? 'La lista parcial incluye todos los kits completos. Los kits nuevos son los completos que aún no aparecen en una lista emitida.'
                  : 'Los rótulos incluyen los kits completos. El pendiente muestra las prendas que faltan por validar.',
            ),

            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.download_outlined),
              label: const Text('Descargar lista parcial'),
              onPressed: () => elegir(VistaPdfMasiva.completos),
            ),
            if (esLista) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.download_outlined),
                label: const Text('Descargar solo kits nuevos'),
                onPressed: () => elegir(VistaPdfMasiva.nuevos),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.download_outlined),
              label: const Text('Descargar pendiente'),
              onPressed: () => elegir(VistaPdfMasiva.pendientes),
            ),
          ],
        );
      },
    ),
    tituloPersonalizado: 'Opciones de descarga',
    cerrarEtiqueta: 'Cancelar',
    esperarCierreCompleto: true,
  );
  return seleccion;
}
