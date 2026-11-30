# Edición administrativa — v55, solo pruebas

## Borradores de Despacho — 142 (aplicado en DEV, 30/10/2026)

Aplicado `142_despacho_borradores.sql` en `igfuafcekcpugpmsoqbe`.
Guarda un borrador privado por usuario y contexto (nuevo, inventario o corrección),
con versión para evitar sobrescrituras entre equipos. No reserva existencias ni confirma despachos.
`142_despacho_borradores_verificar.sql` pasó en el servidor: guardar, recuperar,
actualizar, conflicto de versión, RLS, aislamiento entre dos usuarios y eliminación.
La prueba se revirtió con `ROLLBACK`. Evidencia: `output/verificaciones/dev-borradores-20261030.png`.
No se aplicó a producción.

## Decisión del propietario

Trabajar en `master` y aplicar cambios de base de datos **únicamente en DEV**.
**Prioridad: no perder ningún dato de producción.** No desplegar ahora ni
sincronizar producción con DEV. Cuando se autorice el despliegue, generar un
script independiente a partir de un inventario actualizado de producción.

El archivo `055_edicion_admin.sql` es exclusivo del proyecto de pruebas
`igfuafcekcpugpmsoqbe`. Se preparó con el informe de estructura `(15)` del
1 de octubre de 2026. Rechaza una base que tenga `clientes` o
`devoluciones_cliente`, presentes en el informe de producción `(16)`.
Esta comprobación de estructura es una protección adicional: **verificar
siempre el proyecto seleccionado en el SQL Editor**; no identifica el servidor.

## Aplicación en DEV

1. Seleccionar el proyecto de pruebas en Supabase.
2. Ejecutar todo `055_edicion_admin.sql` en una sola ejecución. Usa transacción
   y puede repetirse. Ante un error, no continuar con fragmentos sueltos.
   Después aplicar `057_corregir_total_sin_lote.sql`. Si 055 o 056 ya están
   instalados, ejecutar únicamente 057. El 056 queda como versión histórica.
   No volver a aplicar 055/056 después de 057: restaurarían reglas anteriores.
3. Actualizar la app local de `master`, apuntando a DEV.
4. Probar con cuentas activas de administrador, Producción y Logística.
5. El SQL Editor debe confirmar éxito antes de considerar la función habilitada.

No se han incorporado credenciales ni un mecanismo de ejecución remota al repo.
Las pruebas automatizadas usan una base PostgreSQL embebida y desechable; no
sustituyen la aceptación con las cuentas y datos de DEV.

## Comportamiento

- Cada celda muestra un lápiz únicamente al administrador, en ambas vistas.
- Se introduce el **total deseado de la fila**, no el incremento.
- La corrección de entregado actúa sobre el total de la fila, sin elegir,
  crear ni modificar lotes. Recepción mantiene su selección de lote; recepción,
  despacho y PNC requieren ubicación.
- Pendientes, estados y días abren el editor de sus datos de origen; no se
  almacenan como valores independientes de las reglas del kardex.
- OP, cliente y fechas esperadas pertenecen a la OP completa. El formulario
  advierte cuántas filas comparten el dato. Código, talla, descripción, OC,
  observación y cantidad pertenecen a la línea; los UUID se conservan.
- La fecha de entrega admite una corrección explícita, incluso quitarla,
  conservando las fechas de los movimientos originales. La corrección tiene
  prioridad sobre la fecha calculada hasta que el admin vuelva a editarla.
- Se revisa una vista previa calculada por el servidor y después se confirma.
  Un token de versión rechaza confirmaciones con información obsoleta, también
  después de una operación exitosa cuya respuesta se haya perdido.
- Todo cambio exige motivo. El historial muestra los últimos 20; el registro
  completo permanece en `admin_correcciones`, con antes/después, actor, lote y
  ubicación. No se borran ni se sobrescriben movimientos del ledger.

## Cambios de base registrados

- Tabla `admin_correcciones`, índices y RLS de consulta para administradores.
- Columnas `items_orden.admin_fecha_entrega`, `admin_fecha_entrega_activa` y
  `movimientos.admin_correccion_id`.
- Las correcciones insertan movimientos con signo del tipo operativo existente,
  vinculados a la auditoría; las operaciones ordinarias siguen siendo positivas.
  Una restricción `NOT VALID` preserva posibles registros históricos inválidos,
  pero se aplica a toda escritura nueva. Revisar los antiguos antes de validarla.
- RPC `admin_es_admin`, `admin_contexto_edicion` y `admin_editar_kardex`.
  Solo cuentas activas con rol admin pueden acceder a las dos últimas.
- Políticas restrictivas impiden que un usuario cambie su propio rol, que un
  cliente inserte/modifique movimientos de corrección directamente y que un
  usuario operativo actualice los datos maestros editables.
- `vista_kardex` conserva las columnas y fórmulas del informe DEV, añadiendo el
  tratamiento de fecha corregida. `vista_stock_ubicacion_detalle` descuenta
  devoluciones con ubicación. `despachar` comprueba ese stock y el saldo global.
- Las RPC de inventario/importación adquieren un bloqueo común **antes** de
  calcular saldos. La corrección es atómica y evita carreras con esas RPC.
  Este bloqueo serializa escrituras en las tablas WMS; tiene espera máxima de
  cinco segundos. Medir con carga DEV antes de aprobarlo para producción.
- Se añaden las tablas maestras a `supabase_realtime` si la publicación existe.

## Corrección del total sin lote (v57, vigente)

El total entregado puede aumentarse o reducirse, incluso a cero, sin depender
de la cantidad de ningún lote. Se agrega un movimiento firmado de entrega,
vinculado a la auditoría y con `lote_id`/`lote_item_id` nulos. No se alteran
lotes, líneas, recepciones, despachos ni existencias por ubicación. Los totales
de los lotes históricos pueden diferir del total corregido; la diferencia
queda explicada por el ajuste administrativo. Afecta solo el producto/talla
de la fila seleccionada, no todos los productos de la OP.

Ejemplo: entregado 10 -> 2 agrega -8 al ledger y recalcula el pendiente.
Se mantienen los límites de cantidades enteras no negativas y de lo pedido,
el motivo obligatorio, los permisos de administrador y la validación de versión.
No modifica retroactivamente correcciones de v55/v56 ya guardadas.

## Corrección independiente de entrega (v56, histórica; sustituida por v57)

Por petición del propietario, el administrador puede reducir el entregado
aunque ya haya más unidades recibidas. Ejemplo: total 28 a 20 aplica -8 al
lote seleccionado; si este tenía enviado 25 y recibido 25, queda enviado 17,
recibido 25 y estado `recibido_con_novedad`. El pendiente de la fila se
recalcula con el entregado 20. Recepciones, despachos y stock no cambian.
La vista previa explica la diferencia, y se conserva el historial completo.
Las demás correcciones pueden conservar o reducir una diferencia ya existente,
pero no incrementarla. El SQL 056 es únicamente de DEV; no ejecutarlo en producción.

## Casos que se rechazan deliberadamente

- Saldos negativos y despachar más de lo recibido/pedido. La entrega corregida
  sí puede quedar por debajo de lo recibido, según la regla v56.
- Reducir una recepción o despacho en una ubicación donde no hay suficiente
  cantidad registrada de esa operación.
- Modificar recepciones de un lote cerrado con faltante definitivo sin
  conciliar primero ese cierre. El total entregado ya no está sujeto a un lote.
- Reducir PNC histórico sin ubicación usando un estante supuesto. Esos eventos
  requieren conciliación explícita previa; no se reparte inventario por defecto.
- Editar cantidades sobre filas ya inconsistentes con las reglas de validación.
  El mensaje no implica que se hayan perdido datos: la transacción no se guarda.

El informe DEV ya presenta diferencias entre PNC, ubicaciones y Aliados. No se
reescriben silenciosamente movimientos históricos ni se migra el flujo de
Aliados como efecto secundario. El modo memoria conserva sus reglas históricas;
las correcciones nuevas sí ajustan el PNC con ubicación. Validar especialmente
los casos históricos en DEV, no solo filas nuevas.

## Pendiente al autorizar despliegue

- Obtener de nuevo la estructura de producción y confirmar la rama publicada.
- Diseñar la migración específica: conservar `clientes`, `devoluciones_cliente`,
  vistas del ERP, importador rico, columnas, restricciones y datos existentes.
- Revisar la restricción positiva de `movimientos` que existe en producción y
  no en DEV. **Este archivo no la elimina ni constituye una migración compatible
  con producción.** También difieren las fórmulas de las vistas de kardex/stock.
- Coordinar la recepción de cinco parámetros con el nuevo frontend. Mantener
  el hotfix de cuatro parámetros hasta el cambio coordinado. Revisar todas las
  sobrecargas; no borrarlas automáticamente ni copiar funciones DEV al ERP.
- Evaluar escrituras directas del ERP y sus transacciones frente al esquema de
  bloqueos. Las RPC cubiertas no garantizan el comportamiento de integraciones
  externas desconocidas.
- Respaldo recuperable verificado, ensayo con estructura equivalente, registro
  de validaciones antes/después, ventana coordinada y recuperación que preserve
  operaciones registradas después del respaldo. No usar reset ni reemplazo de BD.
- Revisar las políticas históricas de acceso directo: esta migración protege
  las nuevas correcciones, pero no convierte toda la aplicación existente a un
  modelo de escritura exclusivo por RPC.

## Validación local reproducible

Flutter: `flutter analyze` y `flutter test --no-pub`.

SQL: instalar `@electric-sql/pglite@0.3.14` dentro de `.dart_tool/sql-test` con
pnpm; esa carpeta está ignorada y es solo una dependencia de pruebas.
Ejecutar `tools/crear_fixture_sql.ps1 -InformePruebas <ruta-del-csv-15>` y
`node tools/test_admin_sql.mjs`. La herramienta reconstruye estructura sin datos
del informe, agrega registros ficticios y comprueba migración repetida, permisos,
rechazos atómicos y conservación de movimientos originales.


## 058: acciones por fila y borrado lógico (solo DEV)

Con 055 y 057 ya aplicados, ejecutar completo `058_borrado_logico_admin.sql` en el proyecto de PRUEBAS y actualizar la app. No volver a ejecutar 055 después: redefine la vista anterior. El script 058 se puede repetir.

- Un lápiz y una papelera por fila, después de Días faltantes, exclusivos del administrador.
- El lápiz abre el formulario existente con lista de campos.
- La papelera solicita confirmación y motivo. Marca `items_orden.admin_eliminado_en` y registra actor, fecha y valores en `admin_correcciones`.
- Oculta solo esa línea de las dos tablas, sus resúmenes filtrados y exportaciones; no elimina la OP ni otras tallas. Los filtros pueden seguir mostrando valores históricos.
- NO anula operaciones ni existencias: los registros siguen disponibles en los flujos operativos e historiales. No es una cancelación de inventario.
- Se conserva el registro original, por lo que es recuperable. No se incluye todavía un botón de restauración; una recuperación debe hacerse mediante una corrección auditada, nunca reimportando ni borrando movimientos.
- La confirmación verifica una versión del servidor; si alguien cambia la OP o sus operaciones, se debe cerrar y abrir nuevamente.

PRODUCCIÓN: pendiente migración específica y revisión del esquema vigente al autorizar despliegue. No ejecutar estos archivos DEV en producción. No se ha conectado ni modificado ninguna base remota.


## 059: reemplazo de tabla por Excel (solo DEV)

Ejecutar `059_importar_tabla_admin.sql` completo DESPUÉS de 055, 057 y 058. Si ya están aplicados, ejecutar solo 059. No ejecutarlo en producción. Luego recargar la aplicación de master.

1. Administrador: en Producción o Logística, pulsar **Exportar tabla**. Se consultan todas las filas activas directamente al servidor, independientemente de filtros/página.
2. Editar la hoja **Kardex**, conservando encabezados, ID FILA y la hoja **Formato**. Para una fila nueva dejar ID vacío. No reutilizar archivos de la exportación antigua.
3. Volver a la misma vista y pulsar **Importar tabla**, seleccionar el archivo e indicar motivo.
4. **Revisar reemplazo** valida todo el archivo y muestra diferencias sin guardarlas. **Confirmar reemplazo de la tabla** aplica todo dentro de una transacción.

Las OP se comparten entre vistas. Los campos no incluidos en una vista se conservan (por ejemplo, importar Producción no reemplaza recibido/despachado ni fecha esperada de Logística). Cantidad pedida y entregado sí afectan ambas. Los estados, pendientes y días se recalculan; las columnas informativas del Excel se ignoran como entrada.

Correcciones de recibido/despachado/PNC: escribir el código de un estante activo en **UBICACIÓN DEL AJUSTE**. Se aplica allí la diferencia de stock. Las cantidades son los totales deseados por fila; los lotes históricos no cambian. Si una reducción abarca varios estantes, conciliarlos antes: el archivo no distribuye cantidades arbitrariamente. No se eliminan ni se reescriben movimientos anteriores.

Protecciones:
- Solo administrador activo, tanto al exportar como al confirmar en SQL.
- Archivo y vista previa obsoletos se rechazan si hubo cambios desde la exportación.
- IDs repetidos, OP/código/talla duplicados, fechas inválidas y cantidades incompatibles abortan toda la transacción.
- Las filas de una misma OP deben coincidir en cliente, número de OP y fecha esperada.
- Archivo vacío rechazado. **Por ahora un archivo que omita filas activas también se rechaza**: está pendiente definir con el usuario el tratamiento de las ausentes. No hay eliminación implícita.
- Máximo 5000 filas y 20 MB por archivo. Si la tabla supera ese límite, ampliar el flujo antes de usarlo; NO dividir el archivo porque es un reemplazo completo.
- `admin_importaciones` guarda contenido importado, motivo, usuario, versión y resumen. `admin_correcciones` conserva el antes/después y los movimientos nuevos enlazados. No hay restauración automática: cualquier reversión debe conciliar las operaciones posteriores.

No ejecutar 055/056 tras las migraciones posteriores. En producción se requiere un paquete específico, previa comparación del esquema y respaldo; no copiar la base de DEV.

Responsive: menú compacto bajo 1200px, fichas de filas bajo 600px, filtros y resúmenes adaptables, paginación multilínea, formularios que apilan campos/acciones, pestañas desplazables y ajustes de login/teclado.


## 060: administración de catálogos y cuentas (solo DEV)

1. Aplicar manualmente `060_administrar_catalogos.sql` en DEV después de 055, 057, 058 y 059. No repetir migraciones anteriores después: pueden reemplazar protecciones y funciones posteriores.
2. Para **crear cuentas**, desplegar también `supabase/functions/admin-crear-usuario` siguiendo su README. El SQL habilita las demás operaciones; crear Auth requiere esta función de servidor. Ninguna clave privilegiada se entrega a Flutter.
3. Recargar la app y entrar como administrador → **Administración**, disponible en las dos vistas y en el menú compacto.

Catálogos: usuarios, estantes, causales de devolución y personal de Logística, Producción y Aliados. Listas con búsqueda y filtro activo/inactivo, creación, edición, desactivación y reactivación. Guardar requiere confirmación.

- Usuarios: número/contraseña inicial en el alta; luego nombre, rol y estado. El número no se cambia para conservar el identificador de acceso. Los registros históricos sin `auth_id` se identifican como sin cuenta de acceso. No se borran cuentas ni movimientos. No se permite desactivar la propia cuenta ni quitar al último administrador con acceso.
- Una cuenta desactivada puede conservar un JWT, pero las tablas/vistas y RPC del sistema rechazan sus operaciones. El perfil se revalida cada 30 segundos; una sesión abierta vuelve al acceso al detectar la baja. La vista elegida por el administrador se conserva durante la revalidación.
- Las funciones operativas validan también el rol vigente en el servidor: Producción y Logística acceden a sus respectivas operaciones; el administrador puede operar en ambas vistas. Una operación que ya estaba en curso al cambiar el perfil puede terminar.
- Estantes: códigos editables sin cambiar el ID. No se pueden desactivar si tienen stock (incluyendo desbalances negativos) o recepciones pendientes. Recepción y Consulta de estantes usan datos activos de Supabase, ya no la lista fija. En memoria se conservan los ejemplos locales.
- Personal: corregir nombres no reescribe los textos históricos. Un nombre desactivado no se reactiva desde «Agregar persona»; debe revisarlo el administrador. Causales conservan su ID y relaciones; al corregir su nombre, los historiales que lo consultan por ID mostrarán la etiqueta corregida.
- Cambios auditados en `admin_catalogos_historial` con actor, fecha y antes/después. Los catálogos no admiten borrado físico desde la aplicación ni escrituras directas de usuarios autenticados.
- Se publica el cambio de catálogos en Realtime cuando la publicación existe, con refresco periódico como respaldo. Selecciones desactivadas se limpian de los formularios.

Pruebas: `node tools/test_admin_sql.mjs`, `node tools/test_admin_usuarios.mjs` (Auth simulado) y `flutter test --no-pub`. La función Auth debe probarse también en DEV tras su despliegue; no se crearon usuarios remotos durante el desarrollo.

PRODUCCIÓN: este archivo no es el paquete de despliegue de producción. Preparar una migración específica contra el esquema vigente y con respaldo cuando se autorice desplegar, conservando todos sus datos.


## 061: operario automático desde la sesión (solo DEV)

Aplicar `061_operario_desde_sesion.sql` completo después de 060, antes de usar los formularios actualizados. No volver a ejecutar 060 después de 061 sin volver a aplicar 061. No ejecutar este archivo en producción.

El responsable de entregas de Producción, reportes no conformes, liberaciones, envíos/liberaciones de Aliados, recepciones, sobrantes e importaciones ERP se obtiene del nombre de la cuenta activa. El formulario lo muestra sin selector. Si un administrador realiza la operación, se registra su nombre.

La base sustituye los parámetros de nombre por el nombre asociado a `auth.uid()` y resuelve las FK del responsable por esa identidad, incluso cuando dos usuarios tienen el mismo nombre. Se mantienen las comprobaciones de roles de 060. Los datos previos no se actualizan ni se borran. Cambiar un nombre en Administración se refleja en operaciones futuras.

Los campos de terceros (quién entregó desde Producción, quién recibió una liberación en Logística, personas de Aliados) siguen siendo independientes del actor que registra la operación. En modo local sin Supabase se muestra «Usuario de demostración».

Pruebas SQL: `node tools/test_admin_sql.mjs`, con base efímera y nombres falsificados; no utiliza conexiones a Supabase. El paquete de producción se preparará contra su esquema real cuando se autorice el despliegue.


## 062: reportes y auditoría del administrador (solo DEV)

Aplicar `062_reportes_admin.sql` después de 061 en PRUEBAS. Luego actualizar la aplicación y abrir menú lateral → Reportes y auditoría. No requiere desplegar otra Edge Function. El SQL agrega únicamente vistas internas y dos RPC de lectura; no modifica ni elimina datos históricos. Las vistas internas no se conceden a clientes; cada RPC verifica administrador activo.

- **Métricas globales:** OP únicas, no líneas/tallas. Activa = alguna línea visible con cantidad pedida mayor a despachada, o NC de Logística/Aliados pendiente. Atrasada = fecha esperada de Producción vencida con saldo por producir, o fecha esperada de Logística vencida con saldo por despachar; fecha comparada en Bogotá. Sin fecha esperada no implica atraso. OP con NC = pendiente_reproceso > 0 o pendiente_aliados > 0. Sobrantes = todos los registros pendientes y sus unidades, aun si su línea fue ocultada.
- **Movimientos completos:** cada fila de movimientos, incluidos ajustes y líneas ocultas. El botón Original muestra todas las columnas originales. Excel incluye una hoja independiente Movimientos originales con todas las columnas, preservando cantidades negativas.
- **No Conforme:** une reportes de devoluciones_produccion y solicitudes de no_conformes_aliados, sin deduplicar eventos reales distintos. Resume reportes y unidades por causal, reportante, cliente, persona relacionada, mes y origen. No representa unidades únicas ni tasa de defectos. El reportante no necesariamente causó el defecto. No existe proveedor de tela estructurado: no se infiere desde notas/personas.
- **Actividad por persona:** movimientos, entregas de lote, última recepción acumulada por línea, NC, liberaciones, sobrantes y resoluciones, correcciones, cambios de catálogo e importaciones. La misma acción puede existir en varias fuentes; se identifica la fuente y no se suman como stock. Las resoluciones históricas sin actor son Sin registrar. Los nombres ligados solo a usuarios se consultan con su nombre actual; los nombres históricos guardados en las fuentes se conservan. Sin una identidad vinculada no se inventa al actor por cercanía de fecha/lote.
- **Filtros:** OP, persona, cliente, tipo, fecha inclusiva de Bogotá, y causal en NC. Se combinan. La vista se pagina en bloques de 50; la descarga incluye todas las coincidencias y criterios, más todas las agrupaciones del consolidado NC. Exportar no modifica tablas.

Carga completa en páginas de 1000 por clave estable y corte temporal del servidor; no existe truncamiento silencioso por el límite de Supabase. Es una consulta de lectura, no un bloqueo del taller: si otras personas corrigen datos durante la carga, actualizar el reporte. Excel usa texto literal (no fórmulas interpretadas desde notas) y cantidades numéricas. Si se exceden límites de Excel, la descarga falla explícitamente y debe acotarse la consulta.

Validación: `node tools/test_admin_sql.mjs` con datos ficticios y sin Supabase, `flutter test --no-pub test/reportes_admin_test.dart`. PRODUCCIÓN requiere su migración específica al preparar el despliegue, conservando todos los registros.

## 063: despacho por cliente y OC (solo DEV)

1. Ejecutar completo `063_despacho_por_oc.sql` en el SQL Editor de **PRUEBAS**, después de 062. No requiere otra Edge Function.
2. Abrir la aplicación actualizada de master. En la importación habitual de órdenes ERP, volver a cargar el Excel con hojas Orden y Tallas si las líneas existentes no tienen OC. El parser relaciona `Orden.Identificador` con `Tallas.Identificador orden` y toma `Orden.No. OC`; conserva texto y ceros iniciales cuando Excel los almacena como texto.
3. La reimportación completa OC vacías en líneas existentes. No reemplaza cantidades ni OC ya registradas, ni borra movimientos. No usar «reemplazar tabla» para este paso.
4. En Logística → Despacho, seleccionar cliente, abrir una card OC y marcar las OP. Cada OP seleccionada muestra sus productos/tallas con cantidades editables; 0 omite esa línea. También se puede completar todo lo pendiente de la OC, incluyendo OP no marcadas.
5. Revisar los retiros por estante antes de confirmar. La distribución usa estantes con stock en orden de código. Si no alcanza el stock para completar una OC, no se guarda parcialmente: elegir cantidades menores mediante selección.

El SQL agrega la cabecera `despachos_oc`, un vínculo nullable en movimientos y RPC con verificación de cuenta activa de Logística/Administrador. La misma transacción valida todas las líneas, pendiente, stock total y por estante, y registra los retiros con el usuario autenticado. La ruta anterior de despacho individual utiliza la misma validación. El identificador de solicitud evita duplicados al reintentar tras una respuesta perdida; mientras se resuelve ese reintento no se puede cambiar la selección. Un fallo al refrescar la tabla después de guardar se informa como actualización pendiente, sin repetir el despacho.

Historial: incluye movimientos de despacho anteriores y nuevos, con cards plegables por cliente/OC/prenda y filtros combinables de OP y fecha. Los registros anteriores sin identidad muestran «Sin registrar». Las operaciones nuevas conservan cabecera de cliente/OC y nombre del actor; los datos descriptivos de prendas antiguas se consultan desde sus maestros. Las correcciones negativas se conservan en el historial.

Pruebas locales: `node tools/test_admin_sql.mjs` y `flutter test --no-pub test/despachos_oc_test.dart test/responsive_test.dart`. No conectan a Supabase. El SQL no elimina ni reinicia tablas. **No ejecutar en PRODUCCIÓN**: al desplegar, preparar una migración contra el esquema vigente, con respaldo verificado y validación de recuentos/saldos, incluyendo la compatibilidad de recepción de 5 parámetros pendiente de ese despliegue. No reaplicar versiones anteriores de las funciones después de 063.

## 064: fecha de despacho e historial por OC (solo DEV)

Aplicar `064_fecha_despacho.sql` completo después de 063 en PRUEBAS. Agrega a `vista_kardex` la fecha del último movimiento positivo de despacho de cada producto/talla. Incluye despachos previos y futuros, y ajustes positivos de despacho; un ajuste negativo no se considera un envío nuevo. No sobrescribe fechas de entrega de Producción ni modifica movimientos. Sin despachos positivos se muestra «Sin fecha» en Logística.

El historial de despachos permite buscar OC y combinar con OP/fecha. Muestra las OP con movimientos coincidentes. Al buscar OC, su estado actual considera todas sus líneas del kardex (incluidas OP sin despachos y líneas ocultas): Completo si ninguna tiene cantidad pendiente por despachar; Parcial en caso contrario. Se separan clientes aunque usen el mismo número OC. El estado no se recalcula sobre los movimientos filtrados. OC históricas que ya no tienen líneas asociadas muestran «Sin datos actuales».

No ejecutar en PRODUCCIÓN: incluir este cambio aditivo en la migración específica del despliegue, preservando todos los datos existentes.
## 071: tiempos de ciclo y Gerencia (solo DEV)

Si 071 ya está instalada y aparece **UPDATE requires a WHERE clause**, ejecutar
completo `072_corregir_updates_ciclos.sql` en DEV. No repetir 071: 072 corrige las
funciones instaladas sin borrar registros ni desactivar protecciones. Actualizar
el dashboard y repetir la importación o el guardado de parámetros que falló.
La versión actual de 071 ya incluye esta corrección para instalaciones nuevas.

Requiere la separación de roles de `070_separar_bodega_despacho.sql`. Ejecutar
`071_ciclos_gerencia.sql` completo una sola vez en ORBILOQ-DEV. Ensayo local:
`powershell -File tools/ensayar_ciclos.ps1`. No aplicar este archivo a producción.

Actualizar también `supabase/functions/admin-crear-usuario/handler.mjs` en la
Edge Function de DEV para permitir crear cuentas Gerencia. Conservar `index.ts`.
Reiniciar Flutter con la configuración de DEV. Administración entra por
**Dashboards → Tiempos de ciclo por proceso**; Gerencia entra directamente al
catálogo de dashboards, sin importación, parámetros ni acciones operativas.

En **Parámetros**, elegir proceso y fecha de vigencia antes de guardar. Los valores
iniciales propuestos son 6/3/3/4/11/2/3 días hábiles más 3 días de reserva total.
Corte y Separado proponen 7.000 unidades/semana; Aliados, 17.000. Son límites
semanales independientes y editables. Las capacidades diarias empiezan vacías.
Trazo propone un umbral de cola de 45 OP, distinto de su capacidad diaria.
No se inserta una vigencia arbitraria: cada valor se guarda cuando el administrador
elige desde cuándo aplica. Una nueva versión no reemplaza las ya asociadas a OP.
La corrección del inicio de un proceso vuelve a elegir la versión para ese inicio.

Excel `.xlsx`, una fila por OP, encabezados en la primera fila:
`N° DE ORDEN | CLIENTE | CANTIDAD | FECHA DE INICIO | COMPRAS | TRAZO | CORTE | SEPARADO | ALIADOS | TERMINADO | LOGISTICA`.
Las fechas pueden ser fechas de Excel, `DD/MM/AAAA` o `AAAA-MM-DD`.
Vacío o `-` borra la fecha anterior de las OP incluidas; la vista previa cuenta esos
borrados. Las OP no incluidas permanecen. Solo se rellena una cantidad vacía si
pertenece a una celda realmente combinada. Máximo 10.000 OP y 20 MB por archivo.
El servidor valida las filas y la revisión; la escritura es atómica y auditada en
`ciclos_importaciones`, legible solo por Administración. Las OP de ciclos no se
vinculan ni modifican automáticamente el kardex operativo.

Los percentiles usan interpolación lineal e incluyen solo duraciones con inicio y
fin conocidos. El total requiere la trazabilidad completa. El filtro histórico se
aplica a la finalización del proceso; el total, a la finalización de Logística.
Capacidad tiene su propio día/semana y aplica el filtro de cliente. Cola inicial +
entradas − finalizaciones = cola final; nunca se suman colas diarias para la semana.
La semana en curso usa carga registrada hasta hoy contra el límite semanal completo.
Un cambio de versión dentro de la semana deja sin comparación semanal (consultar
por día). Las fechas vacías no se proyectan en cascada. Calendario nacional de
Colombia, lunes a viernes sin festivos, excluyendo el día inicial y sin corte horario.


### 073 — Lista de empaque nacional

Aplicar `073_lista_empaque.sql` completo únicamente en ORBILOQ-DEV, después de 070 y antes de usar esta versión de Despacho. No reinicia datos ni modifica los despachos anteriores. Crea catálogo de destinatarios, configuración del consecutivo y documentos emitidos con acceso exclusivo de Admin/Despacho.

1. Reiniciar Flutter tras `flutter pub get` (nuevas dependencias PDF/impresión y logo).
2. En Despacho → Catálogo de destinatarios / consecutivo LE, el administrador importa la hoja **Clientes** del `.xlsm`/`.xlsx`. Columnas B:H: nombre, NIT, quien recibe, ciudad, dirección, teléfono, celular. No se ejecutan macros. Se conservan sedes/contactos diferentes, y reimportar coincidencias exactas no las duplica.
3. Configurar el próximo LE cuando la empresa confirme el consecutivo; no se presupone 1 ni el número del ejemplo. No se puede reutilizar un número emitido.
4. Seleccionar OP de la misma OC/cliente. «Nuevo» crea otra caja/bolsa; «Usar empaque N» agrega una talla a la misma caja. La numeración empieza en 1 para cada despacho. Las cantidades se verifican contra stock y pendiente de cada referencia/talla en cliente y servidor.
5. Tras confirmar el despacho, elegir destinatario/sede. Remisión, ID OC y factura son opcionales y quedan en blanco si no se ingresan. El PDF conserva los datos de catálogo del momento de emisión. Las medidas se convierten de cm a m; el volumen es m³, sin fórmula de peso de transportadora. Peso y volumen se suman una vez por empaque físico.
6. En Historial → movimiento → Lista de empaque PDF se puede emitir lo pendiente o volver a descargar sin descontar inventario. Despachos antiguos sin numeración no generan una distribución inventada.

Ensayo local (sin Supabase): `tools/ensayar_lista_empaque.ps1`. Incluye migración repetible, varias tallas por caja, empaques repetidos, límite de stock, reintentos, consecutivo sin configurar, campos opcionales y documento inmutable. `tools/verificar_lista_empaque.dart` genera un PDF sintético multipágina para verificar formato; admite como argumento la ruta del Excel para comprobar Clientes en lectura sola.

### 078 — Corrección de envíos pendientes de recepción

Solo ORBILOQ-DEV, después de 068. Aplicar `078_corregir_pendiente_recepcion.sql` completo. Las reducciones administrativas de «Entregado por Producción» reducen también los lotes de entrega pendientes, del más reciente al más antiguo, sin reducir recepciones, despachos ni reprocesos. Una línea anulada queda en cero y cerrada con novedad; no se elimina la trazabilidad. La auditoría guarda los lotes antes y después. La corrección y sus lotes se guardan en una misma transacción; la vista previa no escribe.

No cambia registros existentes ni concilia errores anteriores. Los totales históricos sin lote conservan la corrección de saldo original. El despliegue a producción queda pendiente para una entrega posterior: no ejecutar este SQL en producción. Ensayo local: `tools/ensayar_lista_empaque.ps1`; caso 37 → 12 → 0 y comprobación de auditoría en `tools/test_corregir_envios.sql`.

### 079/080 — Historial por LE y corrección de despacho

Solo ORBILOQ-DEV. Aplicar `079_historial_despachos_le.sql` y después `080_corregir_despacho_le.sql`, tras 073. No ejecutar en producción todavía.

El historial agrupa por despacho/LE y permite buscar LE, OC, OP y fechas. Muestra el número de correcciones confirmadas. «Corregir despacho» precarga las prendas y los empaques numerados; exige motivo. Abrir o cerrar el formulario no modifica existencias. Al confirmar, revierte las cantidades anteriores en sus ubicaciones originales, valida y registra las nuevas en una única transacción. Se conservan el ID del despacho y la LE, se archivan el despacho y documento anteriores, y se requiere seleccionar el destinatario para emitir la nueva versión del PDF. Reintentar la misma solicitud no vuelve a descontar ni aumenta el contador. Los ajustes administrativos externos bloquean la corrección hasta conciliarse. Los despachos antiguos sin empaques numerados no admiten reconstrucción automática.

`tools/test_corregir_despacho_le.sql`, ejecutado por `tools/ensayar_lista_empaque.ps1`, comprueba reversión por error, cambio de cantidades, dos correcciones, reintento idempotente, versión obsoleta, conservación del consecutivo, auditoría, historial y control de acceso. Esta migración amplía los movimientos negativos solo para reversiones vinculadas a una revisión de despacho; una política restrictiva impide insertar esa referencia directamente como usuario autenticado.

### 081 — Despacho, Seguimiento e Historial

Aplicar `081_empaque_seguimiento.sql` completo exclusivamente en ORBILOQ-DEV, después de 080. Desplegar también la Edge Function `admin-crear-usuario` actualizada en DEV para crear cuentas con el nuevo rol `seguimiento`, y reiniciar la aplicación de pruebas. No aplicar migraciones anteriores después de 081. Esta versión de la aplicación requiere la nueva tabla de reservas. Los despachos previos permanecen finalizados.

- **Despacho:** confirmar los empaques asigna la LE y reserva prendas por referencia y ubicación. Se mantienen en el stock físico de Bodega, pero se excluyen de la disponibilidad para otros empaques. El consecutivo LE debe estar configurado antes de empacar.
- **Seguimiento:** muestra las LE empacadas. Elegir destinatario/sede y confirmar salida descuenta el stock y emite el PDF en una sola transacción. Remisión, ID OC y factura siguen siendo opcionales. Reintentar o descargar nuevamente no duplica movimientos.
- **Historial:** muestra las salidas confirmadas, búsqueda por LE y contador de correcciones. Corregir precarga el empaque; al confirmarlo conserva LE, incrementa el contador, reserva la nueva distribución y vuelve a Seguimiento para seleccionar destinatario y generar el PDF actualizado. Abrir/cerrar sin guardar no cambia inventario.

El rol **Seguimiento** comparte las funciones de Despacho y abre inicialmente la pestaña Seguimiento. Las reservas también impiden ajustes o retiros que consuman stock comprometido. Las tarjetas se actualizan con el snapshot del inventario y los eventos de reservas.

Validación local: `tools/ensayar_lista_empaque.ps1` instala 081 dos veces y ejecuta `tools/test_seguimiento.sql`: reserva sin salida, doble reserva rechazada, corrección antes/después de la salida, rollback de errores, mismo consecutivo, revisión obsoleta, reintentos, protección del stock y permisos. No conecta con Supabase ni modifica producción.


### 090 — OC opcional del despacho

Aplicar `090_oc_documento_despacho.sql` completo **solo en ORBILOQ-DEV**, después de 089 y antes de usar el formulario actualizado. No repetir migraciones anteriores. No se ha aplicado a ninguna base remota desde esta entrega.

El campo «OC para este despacho (opcional)» del paso Empaques acepta hasta 150 caracteres. Vacío conserva la OC del kardex. Una OC ajustada se guarda en `despachos_oc.oc_documento`, aparece en rótulos, revisión, LE e historial y se exporta en una columna separada «OC del despacho». No cambia `items_orden.oc` ni los cálculos por OC original. Las correcciones precargan este campo, conservan auditoría y exigen regenerar los rótulos modificados. Los documentos emitidos previamente no se reescriben.

La aplicación usa `guardar_empaque_destinatario_v90`: requiere instalar 090 para guardar. La RPC anterior se conserva para clientes anteriores. La nueva solicitud incluye la OC ajustada en su control de reintentos, validaciones y transacción.

Validación: `tools/ensayar_trazabilidad_op.ps1` instala 090 dos veces en PostgreSQL local desechable y ejecuta `tools/test_oc_documento_despacho.sql`. Comprueba OC original intacta, OC documental en historial/Excel/LE, corrección y retorno al valor original, reintentos, fecha de salida y permisos. No conecta a DEV ni producción.


### 091 — Fecha de recibido elegida por el usuario

Aplicar `091_fecha_recibido_libre.sql` completo solo en ORBILOQ-DEV después de 089 (y 090 si se usa la OC documental). Pendiente de aplicación remota. Retira exclusivamente la restricción que exigía que la recepción estuviera entre el despacho y hoy; conserva permisos Admin/Seguimiento, control de versiones, validación de fechas reales y de evidencias. No cambia fechas existentes ni la fecha de despacho.

El calendario y el filtro de recibido permiten los años 1 a 9999. El ensayo local instala 091 dos veces y comprueba guardar 2000-01-01 y 2099-12-31, borrar la fecha y rechazar una fecha imposible o una versión obsoleta. No ejecutar en producción.


### 092 — Peso real por caja o paquete

Aplicar `092_peso_por_empaque.sql` completo **solo en ORBILOQ-DEV**, después de 090, antes de usar esta versión. Pendiente de aplicación remota. No borra datos ni reescribe LE históricas. Instalar también 091 para la fecha de recibido libre.

El catálogo conserva únicamente la tara. La aplicación muestra Paquete y conserva BOLSA como código histórico compatible. Cada pieza física exige peso bruto positivo, mayor o igual a la tara; las tallas compartidas llevan el mismo peso. La LE guarda tara, bruto y neto (bruto menos tara) como una copia independiente del catálogo. Los totales se suman una sola vez por número de empaque.

Las nuevas RPC `admin_empaque_guardar_v92` y `guardar_empaque_destinatario_v92` sustituyen las anteriores. Se retiran permisos a las RPC antiguas para evitar confirmar sin peso; recargar los clientes después de instalar. El ensayo local instala 092 dos veces y prueba pesos inválidos, tallas compartidas, reintentos y conservación de documentos históricos.

### 093 — Destinatarios internacionales
Aplicar únicamente en ORBILOQ-DEV después de 082. Añade el RPC de alta internacional, valida CLIENTES I:Q y separa sus claves de los nacionales. Conserva las instantáneas de despachos y LE. El formato se elige con `tipo_destinatario=internacional`; ausencia de la marca conserva el nacional. No importa automáticamente los clientes del Excel. Ensayo: `tools/ensayar_trazabilidad_op.ps1`.

### 096 — Entregado con novedad y despachos mensuales

Aplicar `096_entregado_con_novedad_dashboard.sql` completo en ORBILOQ-DEV. Amplía los estados permitidos sin modificar filas existentes. Añade `dashboard_despachos_mensuales`, de solo lectura y restringido con `puede_ver_dashboards()`. Agrupa por mes de salida en Bogotá, lunes a viernes, cliente y período; cuenta despachos confirmados y clasifica según estado actual de la revisión vigente. Tránsito/devoluciones solo cuentan en total. Probado localmente con `node tools/test_despachos_mensuales.mjs`; pendiente de ejecución remota.

### 097 — Facturación de LE

Aplicar `097_facturacion_le.sql` completo en ORBILOQ-DEV. Agrega tabla protegida por RLS y RPC con los mismos permisos de Seguimiento, sin modificar movimientos ni documentos históricos. Solo lista LE con fecha de recibido en la revisión vigente. Precarga ID OC desde Orden del ERP; remisión e ID OC son editables y la clasificación completa/incompleta se calcula a partir de los campos. Guarda versión, actor y fecha; rechaza conflictos de versión o revisión. Las correcciones posteriores de una LE requieren completar la nueva revisión. Ensayo: `node tools/test_facturacion_le.mjs`. Pendiente de aplicación remota.

### 098 — Dona de facturación semanal

Aplicar `098_dashboard_facturacion_semanal.sql` después de 097, solo en ORBILOQ-DEV. Consulta de lectura para Administración/Gerencia: agrupa despachos confirmados por semana de salida, lunes a viernes Bogotá, período y cliente; utiliza la misma condición de completada que Facturación. Pendientes incluye LE sin fecha de recibido. No cambia datos existentes. Probado por `tools/test_facturacion_le.mjs`; pendiente de aplicación remota.

### 099 — Opciones administrativas por LE

Aplicar `099_opciones_admin_le.sql` en DEV después de 092. Agrega confirmación con número/fecha opcionales, auditoría privada y control de rol para empaque masivo. Los números duplicados se rechazan y la secuencia automática omite los ocupados. No cambia datos históricos. Pendiente de ejecución remota; ensayo local en `tools/ensayar_trazabilidad_op.ps1`.

### 100 — Puntualidad mensual de salida de bodega

Aplicar `100_dashboard_puntualidad_mensual.sql` en DEV. RPC de solo lectura con `puede_ver_dashboards()`. Agrupa LE liberadas por mes de salida, compara con todas las fechas esperadas de Logística, informa datos incompletos y respeta cliente, período y lunes a viernes Bogotá. Ensayo: `tools/test_puntualidad_mensual.mjs`. Pendiente de ejecución remota.

### 101 — Inventario por ficha técnica y cliente

Aplicar completo `101_inventario_ficha.sql` únicamente en ORBILOQ-DEV, después de 094/095/097/099 y del flujo previo de empaque/seguimiento. Instala transferencias y reversiones inmutables, reservas vinculadas a LE, recepción con destino/split atómica, saldos paginados y aviso Realtime. Mantiene las existencias físicas originales y descuenta inventario de la disponibilidad de la OP. Una LE de inventario cancelada conserva su número y no puede salir ni imprimirse como salida. Facturación no hereda ID OC del pedido de origen para la nueva OC.

**Estado:** validado en PostgreSQL local; aplicación remota pendiente. No ejecuta limpieza ni carga de datos de ejemplo y no debe ejecutarse en producción. El cliente `master` habilita el módulo solo contra el proyecto DEV. Instalar la migración antes de recargar los clientes de pruebas.

Ensayo: PowerShell 7, `tools/ensayar_trazabilidad_op.ps1`; aplica 101 dos veces y ejecuta `tools/test_inventario.sql` con rollback de datos sintéticos. Incluye regresión del flujo existente de empaques, seguimiento y roles. El ensayo usa `.dart_tool/` y no se conecta a Supabase.

### 102 — Orígenes visibles en inventario

Aplicar después de 101, solo en ORBILOQ-DEV. Corrige la consulta de stock por OP para no ocultar existencias por falta de ficha, saldo reservado o estante inactivo. No modifica prendas, cantidades ni fichas. La transferencia conserva sus validaciones. Pendiente de aplicación remota; el ensayo local verifica visibilidad sin ficha y rechazo de la transferencia.

### 103 · Consulta de inventario agrupada

`103_inventario_consulta_agrupada.sql` reemplaza únicamente `inventario_listar`, con los mismos permisos, campos, filtros y paginación. Agrupa los saldos una vez antes de unirlos al kardex. Requiere 101; aplicar después de 102 en ORBILOQ-DEV. Ensayo local validado; pendiente aplicar en DEV. No ejecutar en producción.

### 104 · Despacho de inventario con el asistente habitual

Agrega `inventario_empacar_flujo`: una transferencia y varios empaques en una sola LE. Reutiliza el guardado habitual, valida ítem, cantidad libre y permisos de Despacho/Administrador; conserva idempotencia y reserva atómica. Requiere 101; aplicar tras 102/103 solo en ORBILOQ-DEV. Aplicación remota pendiente.

### 105 · Entrada de inventario por Excel

`105_inventario_excel.sql` agrega importaciones auditadas e idempotentes. Permite artículos de inventario sin `orden_id`, con restricción que mantiene una OP obligatoria para los artículos normales. No crea OP ni movimientos de producción. Las vistas del kardex de producción siguen excluyendo estos artículos por su unión con OP; Inventario los incorpora mediante sus saldos. Conserva la validación de cliente, stock y roles en despacho. La vista previa y confirmación requieren Bodega/Administrador; no crea estantes automáticamente. Aplicar tras 104 exclusivamente en DEV. Ensayo local incluye importación, archivo renombrado, agrupación, no creación de OP, reserva y salida. Aplicación remota pendiente.

### 106 · Solo fichas ingresadas

Reemplaza `inventario_listar` para excluir cliente/ficha sin entradas reales antes de buscar, contar y paginar. Conserva grupos ya reservados, despachados o revertidos aunque no tengan stock libre. Requiere 105; solo DEV. No modifica stock ni movimientos. Aplicación remota pendiente.

### Inventario por talla (107, solo pruebas)

`107_inventario_por_talla.sql` separa el listado por ficha técnica completa, cliente y talla. Solo aparecen combinaciones con entradas reales desde OP o Excel; conserva históricos sin stock libre. Cada fila muestra sus propias cantidades y el detalle/despacho filtra la talla antes de paginar. Aplicar después de 106 en ORBILOQ-DEV antes de usar la nueva interfaz; no modifica cantidades ni datos de producción.

### 108 · Estante de destino al enviar a inventario

El formulario permite elegir un estante activo y conserva el origen de la OP. La migración `108_inventario_estante_destino.sql` registra la ubicación de origen en un ledger privado e inmutable y actualiza los saldos por estante, sin generar recepciones ni despachos ficticios. La reversión libre devuelve las prendas al estante original; las reservas y salidas usan el destino. Roles: Bodega/Administrador. Aplicar después de 107 exclusivamente en ORBILOQ-DEV; aplicación remota pendiente.

### 109 · Historial de transferencias a inventario

Nueva pestaña Historial junto a Disponibles, tanto en Transferir desde OP como en A inventario de Recepción. Reutiliza HistorialAgrupado (búsqueda por OP, fechas, tarjetas desplegables y totales separados de transferencias/reversiones). Carga al abrir la pestaña y vuelve a consultar al entrar de nuevo; incluye fecha, cantidad, motivo, responsable y estantes de origen/destino. Solo Bodega/Administrador. Requiere aplicar `109_inventario_historial.sql` después de 108 en DEV; aplicación remota pendiente.

Inventario: `110_inventario_eliminar_excel.sql` habilita eliminar una entrada Excel completa exclusivamente para administradores, con motivo obligatorio. Rechaza reservas, despachos y ajustes posteriores. Archiva una copia inmutable de la entrada y sus movimientos antes de retirar la recepción del stock; conserva la importación original y su protección contra cargas duplicadas. El botón aparece en el detalle de una entrada Excel. Aplicar únicamente en ORBILOQ-DEV después de las migraciones de inventario anteriores.

Despacho múltiple de inventario: `111_inventario_despacho_multiple.sql` (solo DEV, después de 110) permite marcar varias fichas/tallas del mismo cliente, conservar la selección entre filtros y páginas y revisar cantidades antes del asistente habitual. Preparación FIFO por fecha e ID, limitada a estantes activos, sin reservar hasta confirmar el empaque. Una OC, un destinatario y una LE; las asignaciones por entrada comparten solicitud y LE con clave `(solicitud, transferencia)`. El servidor bloquea y valida todas las existencias, compara empaques por artículo y guarda atómicamente. Cancelar libera todos los orígenes; confirmar salida mantiene trazabilidad por transferencia. Se exige distribuir toda la cantidad seleccionada para conservar el reparto FIFO propuesto. Reintentos son idempotentes. Ensayo local incluye clientes distintos, insuficiencia, roles, rollback, reserva, cancelación y salida múltiple.

Despacho mixto OP/Excel: `112_inventario_cliente_despacho_mixto.sql`, solo DEV después de 111. Corrige la comparación exacta del cliente en `despachar_oc` únicamente cuando existen asignaciones privadas de inventario para la solicitud, actor y artículo. Compara tanto el cliente del artículo como el de todas sus transferencias con `inventario_clave`; permite la OC de destino y conserva intacta la original. El despacho normal mantiene sus restricciones de cliente y OC. Distingue errores por cliente, OC y asignación manual ausente, indicando código y talla. La migración es transaccional, repetible y rechaza definiciones inesperadas. Aplicación remota pendiente; el ensayo reproduce OP con espacios/mayúsculas distintos más Excel, ambos órdenes de selección, reserva, reintento, cancelación, salida y rollback por fallo tardío.


Historial completo de despacho: `113_historial_despacho_completo.sql`, solo DEV después de 112. La pestaña Historial incluye empacados, salidas y cancelados; Seguimiento conserva solo los pendientes. Añade eventos inmutables de empaque, corrección, OC/destinatario/contenido, cancelación, salida, emisión o cambio de documento, seguimiento (incluidas novedades/devoluciones/evidencias), facturación y ajustes administrativos. Los eventos guardan fecha real, responsable y snapshots antes/después; se revierten si falla la operación. La lectura usa la RPC existente y sus permisos, sin acceso directo al ledger. Las consultas/PDF descargados sin cambios no generan movimientos. Se recuperan estados previos y revisiones disponibles con títulos explícitos, sin inventar cambios que no se auditaban. La vista muestra el historial por LE, búsqueda en eventos y fechas, actualización y cantidades despachadas separadas de reservas/cancelaciones. Aplicación remota pendiente.


## 118 · Kit de carretera semanal

Aplicar `118_conductor_kit_semanal.sql` exclusivamente en ORBILOQ-DEV antes de publicar el cliente actualizado. Requiere 114/115. El archivo verifica la marca de DEV, se ejecuta en una transacción y puede repetirse. No cambia inspecciones ni kilometrajes existentes.

- Nuevo registro de 50 puntos, lunes a domingo (America/Bogota). Permite repetir revisiones para documentar correcciones; todas quedan en historial.
- `conductor_registrar_kit` valida acceso, fecha, respuestas, detalles de novedades y vencimientos. Reutiliza el historial privado; solo el administrador puede consultar/exportar respuestas.
- `conductor_resumen_kit` entrega únicamente fecha, cantidad de novedades y vencimientos de la última inspección. Se calcula desde registros, independiente de los documentos editables.
- Avisos dentro del portal: revisión semanal pendiente, novedades, vencido/hoy y bandas de 7/15/30 días. No envía push, correo ni notificaciones con la aplicación cerrada.
- Excel: hoja `Kit semanal`, solo columnas con datos.
- Referencia: artículo 30 Ley 769 de 2002 (https://www.funcionpublica.gov.co/eva/gestornormativo/norma.php?i=5557). Los 50 puntos son el control interno solicitado; no se presentan como una lista textual de obligaciones legales.

Ensayo local (sin Supabase): `powershell -File tools/ensayar_conductor.ps1`. Incluye ejecución repetida de 118 y verificaciones de permisos, validación, resúmenes e historial.

Verificación de instalación (solo lectura):
```sql
SELECT
 to_regprocedure('public.conductor_registrar_kit(uuid,jsonb)') AS guardar_kit,
 to_regprocedure('public.conductor_resumen_kit(uuid[])') AS resumen_kit;
```


### 119 · Autorización de salida y actividades correctivas (solo DEV)
Aplicar `119_conductor_autorizacion_salida.sql` después de 118 en `igfuafcekcpugpmsoqbe` antes de publicar el frontend. No se ha aplicado automáticamente en Supabase. Las salidas de hoy sin decisión aparecen pendientes, incluidos los checklists anteriores a la migración. Solo el administrador puede autorizar/rechazar el inicio de jornada de hoy; requiere observación y no permite autorizar con actividades abiertas del vehículo. Registrar un checklist o cerrar una actividad no autoriza por sí solo la salida.

El administrador abre Checklist → Autorización de salida → Revisar checklists y actividades, revisa los últimos 100 checklists del vehículo seleccionado y crea una actividad por punto con novedad (incluido cierre y kit semanal). Crear una actividad retira una autorización vigente de hoy. El conductor informa solución, y el administrador verifica/cierra o devuelve a pendiente. Los cambios quedan auditados en `conductor_revision_eventos`; no se alteran los checklists originales.

Las notificaciones se muestran dentro del portal, para el vehículo seleccionado, y se actualizan cada minuto mientras está visible, además de la recarga manual. No son notificaciones push con la aplicación cerrada. El resumen periódico no descarga respuestas del checklist. La vista del conductor no recibe esas respuestas. Si falta la migración, se muestra “Aprobación pendiente de activación”, nunca una autorización implícita.

Validación local: `tools/ensayar_conductor.ps1` ejecuta migración repetida y `tools/test_revision_salida.sql` (permisos, privacidad, vehículo ajeno, actividades, bloqueo, auditoría y autorización).

### 120 · LE manual sin perder el automático reservado
Aplicar `120_consecutivo_le_manual.sql` en PRUEBAS después de 099. No está aplicado automáticamente en Supabase ni publicado en producción.

Al liberar un empaque nuevo con una LE manual diferente, el número automático que tenía reservado queda disponible. El próximo empaque automático usa primero el menor de esos números libres. Ejemplo: último automático 2993 → reserva 2994 → confirmación manual 1054 → próximo automático 2994. El contador general no retrocede; esto protege otros empaques que ya tienen número reservado. Se conserva la exclusión de números ocupados, los bloqueos transaccionales, el rechazo de duplicados y la idempotencia de la confirmación.

Solo recupera reservas sustituidas a partir de esta migración y en la primera emisión (`ediciones=0`). No recupera huecos históricos, no renumera documentos existentes y no recicla números de documentos corregidos que pudieron haberse emitido. Configurar explícitamente un nuevo consecutivo global descarta la cola de reservas recuperables y respeta el rango indicado por el administrador.

Ensayo: `tools/ensayar_trazabilidad_op.ps1` instala 120 dos veces y ejecuta `tools/test_consecutivo_le_manual.sql`, además de repetir el flujo administrativo anterior. Incluye sustitución manual, reintento, siguiente automático, número ocupado, confirmación del mismo número, rollback y permisos del asignador interno.


### 121 · Actividades agrupadas, plazo y evidencia
Esta versión reemplaza la regla de bloqueo de 119: la autorización de salida es independiente de las actividades. El administrador puede autorizar con pendientes y crear una actividad seleccionando varios puntos con novedad del mismo checklist. La fecha es el plazo límite. La pantalla principal muestra autorización y pendientes.

La entrega exige foto (cámara o archivo), subida automática a TRANSPORTE y descripción. La RPC registra `entregado_en` con reloj del servidor y `entregado_por`; un reintento idéntico no cambia la hora. El estado pasa a Por verificar; solo un administrador cierra o devuelve a Pendiente. El enlace, la solución y cada transición permanecen disponibles en la auditoría. Las tareas cerradas se muestran al administrador.

Activación pendiente en Supabase: ejecutar `sql/diagnostico/activar_conductor_actividades_pruebas.sql` (incluye 119 y 121 en una sola transacción, exclusivo DEV). Alternativamente ejecutar 119 y luego 121. Publicar también el frontend. No basta con publicar la aplicación: sin RPC, se muestra configuración incompleta, sin afirmar que no existan actividades. No se aplicó remotamente en esta sesión.

Pruebas: `tools/test_actividades_agrupadas.sql` dentro de `tools/ensayar_conductor.ps1`, y `test/revision_salida_test.dart`. Abarcan autorización con pendientes, selección, plazo, foto obligatoria, entrega idempotente, privacidad, aislamiento, permisos y vista adaptable.


### 122 · Motivos atendidos y seguimiento en Asignar actividad
Los motivos con una actividad asociada (Pendiente, Por verificar o Cerrada) desaparecen de la selección para ese mismo checklist. No se borran las respuestas originales. Una nueva inspección puede volver a generar una actividad por una nueva novedad del mismo elemento.

Al crear, el formulario permanece abierto, limpia los campos y muestra la tarjeta con descripción, motivos, plazo, estado, foto/solución y fechas de entrega/cierre. Tiene actualización manual. El administrador sigue verificando la entrega desde Autorización y actividades; Cerrada se muestra como Completada en las tarjetas informativas.

Aplicar `122_conductor_motivos_atendidos.sql` después de 121 en pruebas, o usar el SQL combinado de activación (119+121+122). Luego publicar frontend. No se aplicó remotamente. La RPC evita que una pantalla antigua reasigne un motivo ya atendido. Ensayo: `tools/test_motivos_atendidos.sql` y `test/revision_salida_test.dart`.

### 123 · Panel administrativo de flota (solo DEV)
Los administradores entran al panel de flota en lugar del inicio del conductor. El resumen muestra todos los vehículos y permite filtrar por autorizaciones pendientes, actividades pendientes/vencidas, entregas por verificar y avisos documentales. Cada vehículo tiene expediente con resumen, inspecciones/salida, actividades, mantenimiento, documentos e historial con exportación existente.

El administrador puede registrar mantenimientos y actualizar documentos. Las inspecciones diarias se siguen diligenciando desde el rol conductor. La asignación por número de usuario conserva los actores e historial previos, desasigna el vehículo anterior del conductor y bloquea el cambio cuando hay una jornada abierta hoy en cualquiera de los vehículos afectados. Los vehículos sin conductor permanecen visibles en la flota. Se conserva la restricción existente de un inicio y un fin por vehículo por día.

Activación: ejecutar `123_conductor_panel_flota.sql` después de 122 en Supabase PRUEBAS (`igfuafcekcpugpmsoqbe`) y publicar el frontend. No se ha aplicado remotamente ni se modifica producción. Sin la RPC, la interfaz informa la migración pendiente. La consulta resumen es exclusiva de administradores y no descarga las respuestas ni evidencias de todos los checklists.

Validación: `tools/test_flota_admin.sql` (flota completa, permiso exclusivo, reasignación, historial conservado, bloqueo de jornada y acceso del conductor), migración repetida mediante `tools/ensayar_conductor.ps1`; `test/flota_admin_test.dart` valida navegación a expediente y tamaños 320, 390 y 1440 px.

### 124 · Ficha del conductor, documentos y vistas previas
La ficha incorpora documento y foto del conductor, vigencia desde/hasta, expedición, valor, observaciones y archivo por documento. Conserva las claves históricas de vencimiento. Las imágenes se consultan mediante la función conductor-evidencia autenticada; los PDF muestran miniatura cuando Drive la ofrece y permiten abrir el original. No se hacen públicos los archivos ni se guardan bytes en la base.

Activación pendiente en PRUEBAS: aplicar 124_conductor_ficha_documentos.sql después de 123, desplegar conductor-evidencia actualizada y publicar el frontend. La migración limpia los datos personales y la licencia de la ficha al cambiar conductor, conservando los registros históricos y documentos del vehículo. No aplicada remotamente.

Validación local: test/ficha_vehiculo_test.dart, test/vista_evidencia_drive_test.dart, tools/test_conductor_evidencia.mjs y tools/test_ficha_documentos.sql dentro del ensayo PostgreSQL temporal.

Activación 2026-10-23: migración 124 ejecutada correctamente en ORBILOQ-DEV (igfuafcekcpugpmsoqbe), confirmada por SQL Editor. Función conductor-evidencia desplegada desde Dashboard con handler, preview e index consolidados en index.ts, sin cambiar secretos ni permisos. Incluye alternativa al original autenticado si falta la miniatura. Evidencias locales: .dart_tool/despliegue-preview-dev.png y .dart_tool/migracion124-dev.png. Pendiente comprobar la foto real con la sesión del usuario en la aplicación; el despliegue y la migración sí están confirmados. No se publicó frontend ni se modificó producción.


### 125 · Periodicidad del mantenimiento (pendiente de aplicar)
Ejecutar `125_conductor_periodicidad_mantenimiento.sql` después de 124, solo en ORBILOQ-DEV. Conserva inicio y fin en el registro y guarda por vehículo la última finalización de cada servicio. No modifica el acceso al historial privado. Calcula aceite a +8.000 km; el cliente calcula los controles de ocho días desde el fin. Los registros antiguos sin servicio estructurado se conservan, pero no se interpretan automáticamente como una periodicidad. No requiere columnas nuevas. Ensayo local: `tools/ensayar_conductor.ps1`.

### 126 · Revisión preventiva trimestral (pendiente de aplicar)
Ejecutar `126_conductor_revision_preventiva.sql` después de 125, solo en ORBILOQ-DEV. Admite el servicio `revision_preventiva` y conserva su última finalización por vehículo. El cliente calcula tres meses calendario; si el día no existe, usa el último del mes destino. No cambia las otras periodicidades.


### 127 · Actividades vinculadas a mantenimiento (pendiente de aplicar en DEV)

Aplicar `127_conductor_actividades_mantenimiento.sql` después de 126, antes de utilizar el formulario actualizado. Permite actividades desde checklist o independientes por vehículo. El administrador define preventivo/correctivo y el trabajo; el conductor recibe el formato precargado y bloqueado. La entrega guarda mantenimiento y actividad «Por verificar» en una transacción; únicamente el administrador valida o solicita corrección. Conserva el flujo anterior de las actividades existentes sin clasificación. Incluye las independientes en resumen, flota y notificaciones.

Validación local: `tools/test_actividades_mantenimiento.sql` cubre permisos, ambos orígenes, selección inmutable, rechazo de duplicados, entrega, devolución y cierre. La migración se ensaya dos veces para comprobar idempotencia. No aplicada a Supabase desde este cambio.

### 128 · Kit semanal administrativo y EPP diario

`128_conductor_kit_admin_epp.sql`: aplicar en ORBILOQ-DEV después de 127. Restringe el registro semanal al administrador, añade Kit antiderrames obligatorio (51 puntos) y exige botas de lluvia, impermeable, guantes de trabajo y chaleco reflectivo en salida y regreso (31 puntos). No modifica registros anteriores. Pendiente de aplicación en DEV.

Masiva 135: permite que el empacador también valide su propio kit, por solicitud operativa. Conserva identidad autenticada, permisos de Masiva, consumo de inventario, auditoría e incidencia MAL EMPAQUE por asignación tardía. Aplicar 135_masiva_validador_empacador.sql después de 134, solo DEV. Ensayo local: sql/tests/135_masiva_validador_empacador_test.sql (misma persona, registro previo/tardío, reintentos, exceso, empaque y reinicio).

Masiva 136 (aplicada solo en ORBILOQ-DEV): usa public.empaques, el catálogo de Despacho, sin copiar registros. Agrega peso_promedio_masiva_kg opcional, editable desde Masiva; al omitirlo, el editor de Despacho conserva su valor. Nuevos contenedores Masiva exigen promedio configurado. Los antiguos conservan empaque_id y snapshot; los nuevos usan empaque_catalogo_id. Editar o desactivar un empaque no altera cajas ni documentos emitidos. Se deshabilita guardar_empaque del catálogo duplicado. Verificación remota: 21 tablas y 70.298 filas originales conservadas. Ensayo local: sql/tests/136_masiva_catalogo_compartido_test.sql; pruebas de interfaz: test/masiva_catalogo_compartido_test.dart.

Masiva 137 (aplicada solo en ORBILOQ-DEV): el logo de Quiromar queda compartido como predeterminado para las operaciones existentes y las nuevas después de cargarlo desde Identidad de los documentos. El logo de cliente sigue perteneciendo a cada operación. Los snapshots de documentos ya emitidos no se modifican.

Masiva 138 (instalación confirmada en ORBILOQ-DEV el 2026-10-30): corrige el cambio del logo predeterminado de Quiromar incluyendo `WHERE logo_empresa IS DISTINCT FROM ...` en la actualización global. Sin este parche, el entorno rechaza el guardado con `UPDATE requires a WHERE clause`. Aplicar `138_masiva_logo_empresa_update_seguro.sql` después de 137; no modifica producción.

Masiva 139 (aplicada y verificada en ORBILOQ-DEV el 2026-10-30): fecha de PDF por lista, actualizada en generación y reimpresión. Recupera la última fecha de los documentos existentes. Se normalizan saltos CRLF al modificar las funciones del servidor. Prueba remota de reimpresión y actualización de fecha ejecutada dentro de una transacción revertida.

Masiva 140 (aplicada y verificada en ORBILOQ-DEV el 2026-10-30): agrega `masiva_recepcion_historial`, consulta paginada de los movimientos de recepción confirmados para la pestaña Historial del puesto de recepción. Devuelve fecha, SKU, prenda, proveedor, orden, remisión, cantidad y operario. Aplicar `140_masiva_recepcion_historial.sql` después de 139; no modifica movimientos existentes ni producción. Se comprobó la consulta con una operación existente.

Despacho 141 (aplicada y verificada en ORBILOQ-DEV el 2026-10-30): elimina el límite de fechas del ajuste administrativo de salida para que el calendario permita días anteriores o posteriores a hoy. Aplicar `141_despacho_fecha_salida_libre.sql` después de 120. La fecha seleccionada se guarda en el despacho, sus movimientos, el historial y la lista de empaque. Se comprobó que 1999-01-15 y una fecha 30 días posterior a hoy superan la validación de fecha; la prueba utilizó un despacho inexistente y no confirmó una salida real.

### 152 · Consolidar empaques y retirar el origen vacío (2026-11-30)

`152_masiva_consolidar_empaques.sql` aplicada y verificada únicamente en
ORBILOQ-DEV (`igfuafcekcpugpmsoqbe`), después de 148. Al mover el último kit a un
contenedor existente de la misma lista, elimina el contenedor de origen que quedó
sin kits. El traslado, la eliminación y su auditoría se guardan en una sola
transacción. La auditoría de `embalar` conserva `empaque_anterior`,
`empaque_actual` y el snapshot completo `empaque_eliminado` (null si no se eliminó).
No limpia otros contenedores vacíos ni renumera los restantes. No mueve kits al
instalar la migración. Conserva reapertura obligatoria, tipo del destino, permisos,
bloqueos e inventario. La instalación tolera LF y CRLF del editor de Windows.

Uso: reabrir el kit con motivo, seleccionar **tipo y número del destino** y pulsar
Guardar cambios. Si quedan otros kits en el origen, se conserva ese empaque. Para
documentos posteriores se genera una nueva versión con los empaques actuales;
reimprimir una versión anterior mantiene su distribución histórica. ORBILOQ no
recalcula una guía externa ni su tarifa al editar el kit.

Verificación local: `node tools/test_masiva_consolidar_empaques.mjs`, usando el
PGlite ya instalado en `.dart_tool/sql-test`. Carga migraciones reales y ejecuta
`tests/152_masiva_consolidar_empaques_test.sql`: tres a dos bultos, origen
compartido, último kit restante, tipo incompatible, renumeración, empaques
históricos, reintento, aislamiento, operación cerrada, permisos, snapshots,
cantidades, stock/créditos, documentos y rollback ante fallo posterior al DELETE.
Repetición de la migración sin cambios de función ni permisos. Todos los fixtures
se revierten. La comprobación de 148 que esperaba rechazar la consolidación quedó
superada por estas pruebas de 152.

Verificación remota: prueba sintética mediante el editor autenticado, rol
`authenticated`, dentro de BEGIN/ROLLBACK. Resultado:
`OK 152 DEV: 3 a 2 bultos, traslado, auditoria, reintento, tipos, cantidades y documentos; fixtures revertidos`.
Función OID 20568, ACL, SECURITY DEFINER y configuración conservados. Comparación
de la definición completa: únicamente cambió el bloque previsto. Antes/después:
17.498 kits, 2 contenedores, 118 auditorías y 17 documentos; ningún fixture quedó
guardado. Interfaz: 36 pruebas de widgets aprobadas y revisión de capturas en
390/768/1440 px, con repositorio simulado, más 10 pruebas de documentos aprobadas.
No se trasladaron kits reales ni se
desplegó a producción. No requiere recompilar el frontend.

Promoción posterior autorizada: equivalente `sql/produccion/019_masiva_consolidar_empaques.sql`
aplicado y verificado en producción el 2026-11-30; ver su registro en el README de
producción. El ensayo local también comprueba la equivalencia, guardia de identidad
e idempotencia de 019 sobre la versión previa.

### 153 · Tipo del contenedor de destino al trasladar (2026-11-30)

`153_masiva_tipo_destino.sql` aplicada y verificada en ORBILOQ-DEV. Después de
152, permite trasladar un kit reabierto a un contenedor existente conservando el
tipo real del destino, aunque el formulario siga mostrando el del origen.
No cambia el destino ni sus otros kits; el origen vacío sigue retirándose y
auditándose. Se mantienen las protecciones para cambios del mismo contenedor
compartido y asignaciones iniciales incompatibles. Pruebas locales:
`tests/153_masiva_tipo_destino_test.sql`, ejecutadas por
`node tools/test_masiva_consolidar_empaques.mjs`, con fixtures revertidos.
Prueba remota sintética bolsa → caja aprobada sin cambiar manualmente el tipo;
permisos y conteos DEV conservados. Equivalente de producción 020 aplicado y
verificado en la misma fecha; ver README de producción para alcance y límites.

### 143 · Placas de Quiromar en Seguimiento (2026-10-30)
Aplicada y verificada en ORBILOQ-DEV (`igfuafcekcpugpmsoqbe`) mediante el editor SQL autenticado. `seguimiento_placas_quiromar()` reutiliza `seguimiento_acceso()` y devuelve exclusivamente las placas de `conductor_vehiculos`; no expone documentos, conductor, kilometraje ni checklist. No modifica vehículos ni entregas.

Verificación: 2 placas / 2 vehículos, acceso anónimo bloqueado y consulta sin sesión rechazada. Ver `143_seguimiento_placas_quiromar_verificar.sql` y `output/verificaciones/seguimiento-placas-dev.png`.

### 154 · Sector en Listado maestro (2026-11-30)

`154_masiva_sector_listado.sql` aplicada y verificada únicamente en ORBILOQ-DEV
(`igfuafcekcpugpmsoqbe`). El Listado maestro muestra Sector después de Sede,
reutilizando `masiva_listas.sector`, guardado desde el Excel. Incorpora el campo
a la búsqueda general y a los filtros globales existentes: selección múltiple,
valores sin registrar y combinación con otras columnas. Las opciones consideran
toda la consulta, no solo la página visible. El informe Excel comparte la misma
definición de columnas e incluye Sector. Sin cambios de tablas ni datos.

Verificación remota de solo lectura sobre MASIVA PRUEBA III 2026: las 1.015 listas
conservan un único sector por lista en su fuente importada; el filtro por sector
y su combinación con ciudad coinciden con las cantidades consultadas directamente.
Función OID 20734, propietario, permisos, STABLE, SECURITY DEFINER y configuración
conservados; comparación completa de la definición limitada a los cambios previstos.
Antes/después: 58.722 filas fuente y 17.498 kits, sin modificaciones.

Ensayo PostgreSQL: `node tools/test_masiva_sector_listado.mjs`, con importación
sintética mediante la RPC real, paginación de 37 listas, aislamiento, filtros,
facetas, permisos e idempotencia LF/CRLF. Todos los fixtures se revierten.
Interfaz: cinco pruebas nuevas en `test/masiva_maestro_sector_test.dart` y trece
pruebas de regresión aprobadas; una prueba opcional omitida por ausencia de su
Excel externo. Análisis Dart sin incidencias. Revisión visual independiente en
390/768/1440 px, incluyendo la consulta y aplicación del filtro. No desplegado
a producción. En el navegador local se comprobó el valor de Sector y la búsqueda,
selección y aplicación de TRANSPORTADORA con datos reales de DEV; la columna
señala el filtro activo y las filas muestran el sector seleccionado.

Promoción posterior autorizada: equivalente `sql/produccion/021_masiva_sector_listado.sql`
aplicado y verificado en producción el 2026-11-30; frontend publicado como
`20261130-sector-listado`. Ver el registro de producción para evidencia y límites.

### 155 · Contador de kits empacados (2026-11-30)

Aplicada y verificada `155_masiva_contador_kits_empacados.sql` en ORBILOQ-DEV.
La columna Kits empacados contaba kits con contenedor y al menos una prenda
validada; omitía kits terminados todavía sin contenedor o sin validaciones.
Ahora cuenta cada kit con fecha de armado o contenedor asignado. La segunda
condición conserva los históricos con evidencia de empaque pero sin fecha de
armado; no se inventan fechas ni se deduce empaque solo por estar validado.

El contador anterior se conserva como alias interno `kits_con_contenedor` para
mantener el criterio existente de Estado COMPLETO. No modifica bultos, pesos,
volumen, documentos, inventario, tiempos ni acciones. Por decisión expresa del
usuario se conserva la validación directa y el registro paralelo: no se impone
un bloqueo nuevo ni se fuerza el contador a ser mayor que las validaciones.
Tabla de escritorio, tarjeta móvil, filtros y Excel usan el mismo campo del
servidor; no requiere recompilar frontend.

Ensayo local `node tools/test_masiva_contador_kits_empacados.mjs` aprobado:
casos sintéticos 632/516/857, varias prendas por kit, armado sin validar,
históricos con caja, ambas condiciones sin doble conteo, ausencia de evidencia,
estado/bultos, filtros, vista base, registro real por RPC (iniciar/pausar/terminar),
idempotencia LF/CRLF, permisos y equivalencia exacta DEV155/producción022.
Incluye regresión de filtros de Sector154. Todos los fixtures se revierten.
Revisión independiente sin defectos bloqueantes; consumidores responsive sin
cambios de composición. Tabla local actualizada sin errores de consola.

Verificación remota de solo lectura con authenticated sobre listas existentes;
contador y filtro coinciden con la evidencia de empaque. OID20734, propietario,
ACL, STABLE, SECURITY DEFINER y configuración conservados; comparación completa
de definición limitada al delta previsto. 17.498 kits y 58.722 filas fuente antes
y después. Equivalente022 aplicado a producción dentro de esta misma corrección
solicitada sobre el caso productivo; ver su registro para resultados y límites.

### Consultas de lectura 156 · 2026-11-30

Aplicada `156_optimizar_consultas_lectura.sql` en ORBILOQ-DEV. Comparación completa A/B real aprobada, Kardex102→22ms y Resumen48→33ms. Maestro Base sin opciones5005→4161ms; con todas las facetas sigue alrededor de13,7s. Lectura autenticada WMS completa y flujos reales de Producción, Bodega y Despacho comprobados. Sin cambios de datos operativos. Equivalente producción023 aplicado con guardias de entorno/definición/metadatos. Informe: `docs/consultas-rendimiento-20261130.md`.
