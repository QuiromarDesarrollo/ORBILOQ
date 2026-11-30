# Optimización de consultas · 30 de noviembre de 2026

Solicitud: reducir la lentitud de producción conservando Nano y sin reiniciar.

Se consultaron definiciones, estadísticas históricas, planes y actividad en los proyectos reales. Las estadísticas acumuladas desde septiembre situaban las lecturas paginadas de lotes, Kardex y Maestro entre las consultas con mayor costo. No se interpretan esos promedios históricos como una medición actual. Durante el diagnóstico, incluso una consulta mínima de estado productiva agotó la conexión y la página de conexiones mostró cero consultas bloqueadas; hay una degradación adicional del servicio, no demostrada como un único problema de SQL.

## Cambio aplicado

- DEV156 / producción023 conservan los datos y modifican solo definiciones de lectura.
- Kardex calcula la última fecha positiva de despacho en la agregación existente, eliminando la subconsulta correlacionada por artículo. Mantiene columnas, fórmulas, fechas administrativas, OID, propietario, ACL y opciones de vista.
- `masiva_consultar` agrupa los totales de kits, inventario y fechas en menos recorridos. El promedio por kit conserva la semántica de las asignaciones finalizadas, incluso ante relaciones históricas entre operaciones.
- Maestro elimina una materialización intermedia usada una sola vez. No cambia sus filtros, facetas, columnas, paginación, métricas ni permisos.
- `wms_snapshot_lectura()` devuelve las cuatro fuentes operativas en una llamada y calcula cada vista una sola vez. Sustituye múltiples páginas que repetían uniones y agregaciones, incluidas páginas finales vacías. Devuelve JSON completo, sin límite de filas de REST.
- El cliente conserva la consulta independiente de saldos de inventario, la deduplicación y la barrera que exige datos posteriores a una escritura. No retiene snapshots antiguos. Solo vuelve a REST cuando el servidor confirma que falta exactamente el RPC; no duplica carga ante timeout, denegación o respuesta inválida.

El RPC es STABLE, SECURITY INVOKER, exige cuenta activa y conserva RLS/permisos de las lecturas previas; PUBLIC y anon no pueden ejecutarlo. Las funciones Masiva conservan su identidad, propietario, ACL, SECURITY DEFINER y configuración anterior. No se modifica configuración global, capacidad, reinicio, políticas RLS ni datos operativos.

## Verificación

Ensayo real DEV en una misma transacción REPEATABLE READ, comparando JSON completo antes/después y revirtiendo la prueba:

| Consulta | Antes ms | Después ms | Resultado idéntico |
| --- | ---: | ---: | --- |
| Kardex, 740 filas | 102,01 | 22,03 | Sí |
| Listado sin opciones, 1.015 listas | 214,25 | 153,56 | Sí |
| Listado con opciones | 182,58 | 197,30 | Sí |
| Base sin opciones, 29.361 artículos | 5.004,67 | 4.161,19 | Sí |
| Base con opciones | 13.568,22 | 13.692,74 | Sí |
| Resumen | 48,04 | 32,68 | Sí |

La mejora de Maestro con todas sus facetas no está acreditada: esa consulta continúa siendo costosa. Se descartó una reescritura más amplia porque empeoró el rendimiento local aunque sus datos coincidían.

Después se instaló DEV156 persistentemente. Comprobación real con authenticated: 740 filas de Kardex, 15 de stock, 13 de lotes y 4 reservas; todos los conteos coinciden con las fuentes. La consulta conjunta y los conteos de contraste tardaron 139,27 ms. La aplicación DEV compilada cargó Producción, Bodega y Despacho; la búsqueda de OP90006 devolvió sus dos referencias y totales. Se abrió el formulario de despacho sin confirmar movimientos.

96 pruebas Flutter de regresión aprobadas y análisis de los cuatro archivos Dart modificados limpio. Los 15 nuevos casos de transporte pasaron también por separado sin inventario y con inventario habilitado. Se verifican más de 1.000 filas por fuente, páginas de respaldo limitadas a 500, reintentos, errores de permisos/tiempo/formato y escritura durante lectura pendiente.

Pruebas PostgreSQL reproducibles, desechables y sin red:

- `node tools/test_consultas_masiva.mjs`: 15 combinaciones de Maestro, 11 vistas de resumen, filtros disyuntivos, fechas de Bogotá, operaciones vacías, metadatos, guardia de entorno, idempotencia LF/CRLF y regresiones Sector154/contador155.
- `node tools/test_consultas_wms.mjs`: 1.501 artículos/lotes, igualdad completa de Kardex y snapshot, fechas administrativas, movimientos positivos/negativos, cuenta inactiva/anon denegados, ACL/OID/opciones preservados y parche exacto repetible con CRLF.

El fixture `156_lecturas_antes.json` contiene exclusivamente definiciones de código previas, sin registros ni credenciales. Los respaldos remotos y diagnósticos quedan en `.dart_tool/consultas-20261130`, fuera de Git.

## Estado de producción

Producción023 fue ejecutada en el proyecto `cxrflhgnxvomcvxzugda`, operación Masiva III2026. El editor confirmó `lecturas156`, hash Kardex `08c871006959aee38fd093b338c502c8`, invocador estable y acceso autenticado/anon correcto. Los hashes previos y posteriores y la preservación de metadatos se verifican dentro de la migración, que aborta ante cualquier diferencia. No hubo escrituras operativas.

Las primeras comprobaciones funcionales productivas agotaron la espera del servicio, incluso la lectura nueva aislada. Esto no demuestra una mejora de tiempos en producción y no se presenta como problema resuelto. Se publicará el cliente que aprovecha el RPC para reducir las solicitudes repetidas y se comprobará nuevamente el comportamiento servido. No se reinició ni amplió el servidor.

Para revertir comportamiento ante una regresión, volver al frontend anterior y restaurar con CREATE OR REPLACE las definiciones previas del fixture; conservar propietario/ACL/opciones. El RPC de solo lectura puede permanecer sin uso. No requiere restauración de datos ni reinicio. Antes de restaurar, contrastar las definiciones actuales para no sobrescribir cambios posteriores.

## Publicación y recuperación ante error inicial

Primera publicación completada: fuente `4c1b7e1`, web `15bd528`, Pages `46522810009` correcto. Ocho recursos HTTP200 coinciden byte por byte con lo publicado; el navegador productivo cargó `main.20261130-consultas.dart.js` y su bootstrap versionado. Autor/publicador: EstebanOsunaIng (`estebanosunaing@gmail.com`).

Diagnóstico posterior: servidor iniciado el22/09/2026, máximo60 conexiones,18 conexiones cliente y cero bloqueadas. Los catálogos revisados son pequeños y tienen mantenimiento automático; no se justificó VACUUM ni cambio de configuración. Los registros de PostgREST muestran PGRST002 durante carga de metadatos y su recuperación a las17:02:03: consulta de caché4777,4ms y carga502,8ms. No se confunde esa incidencia transitoria con una falla persistente del catálogo. La comprobación HTTP de tabla con límite0 respondió200 pero tardó19,4s; auth/health2593ms frente a578ms de DEV. Continúa variabilidad externa además del costo de las consultas. Referencia del mecanismo de caché, sin reinicio: https://docs.postgrest.org/en/v13/references/schema_cache.html .

Se probaron otras variantes de facetas —agregados simultáneos, límites locales de memoria y lotes de2/4 columnas— y se descartaron: aunque conservaban datos, no demostraron una mejora global consistente con memoria suficientemente acotada. No se aplicaron a DEV ni a producción; no se modificó work_mem del servidor ni de funciones.

En la prueba productiva apareció un fallo adicional de interfaz ya existente: cuando falla la primera carga y todavía no hay snapshot, `AsyncValue.value` relanza el error al construir el menú de administrador, dejando la pantalla gris. Se cambian únicamente las dos lecturas del snapshot usadas por el menú y el proveedor Kardex a `valueOrNull`. Se conservan hasError, el aviso, el mensaje de fallo, el bloqueo de exportación sin datos y Reintentar; no se considera una lista vacía como carga exitosa.

La regresión reproduce la falla antes del cambio en390×844 y1440×900; después comprueba navegación/aviso, un solo reintento y llegada de datos. Las21 pruebas de recuperación, sincronización y tarjetas pasaron; análisis de los tres archivos limpio. Revisión independiente aprobada y aplicación DEV compilada cargando737 referencias normalmente. Esta corrección de recuperación se publica después de esa validación DEV y no necesita SQL adicional.

### Cierre de publicación y límite observado

La corrección de recuperación se publicó como `20261130-recuperacion`: fuente `4d4237f`, web `34bc88e`, Pages `46526111768` completado correctamente. GitHub confirma actor y autor EstebanOsunaIng, correo `estebanosunaing@gmail.com`. Ocho recursos servidos HTTP200 vuelven a coincidir byte por byte; el navegador autenticado carga el JavaScript y arranque de esa versión. Regresión final conjunta: **98/98**, sin fallos.

Comprobación visual productiva real de la corrección: ante `57014 / canceling statement due to statement timeout`, la pantalla conserva el encabezado, el aviso «No se pudieron actualizar los datos» y **Reintentar**, en lugar de quedar gris. Al pulsarlo inicia una sola sincronización y deshabilita temporalmente los botones para evitar duplicarla. El resultado final de la carga se documenta por separado; esta prueba verifica la recuperación de la interfaz, no la solución de la lentitud.

No se acredita una carga operativa productiva satisfactoria: las comprobaciones SQL de Resumen/lectura conjunta y la aplicación han encontrado timeouts o conexión agotada. Las mejoras de consultas están aplicadas y probadas en DEV, pero la lentitud productiva **no se considera resuelta completamente**. No se solicitaron ni aplicaron aumento de capacidad, reinicio, modificación global de memoria/tiempos, cierre de sesiones de otros usuarios ni cambios de permisos existentes o datos. No se enviaron mensajes a soporte.

El único reintento productivo manual de cierre terminó también con57014; los controles volvieron a habilitarse y el aviso permaneció visible. No se repitieron reintentos en bucle. Se cerraron las pestañas de diagnóstico y el servidor temporal de entrega SQL; la aplicación local DEV sigue disponible en127.0.0.1:8085.

Comprobación adicional acotada: se intentó medir solamente la agregación de Kardex con EXPLAIN ANALYZE, authenticated, límite local25s y ROLLBACK. El editor devolvió «Connection terminated due to connection timeout» sin plan. Por tanto no se obtuvo evidencia para dividir el RPC en partes ni se publicó esa alternativa sin medir. Se cerró también esa pestaña; no quedan diagnósticos SQL ejecutándose desde el navegador.
