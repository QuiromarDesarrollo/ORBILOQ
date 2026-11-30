# Correcciones de Maestro y cargas de la aplicación — 30/11/2026

El usuario autorizó corregir dos errores de Maestro, comprobar primero en
ORBILOQ-DEV y publicar después en producción. También solicitó revisar las
cargas de todas las pantallas. Esta entrega no modifica esquema, permisos,
inventario, kits, movimientos ni reglas de empaque o validación.

## Errores corregidos

- La actualización automática de Maestro utilizaba el texto que se estaba
  escribiendo, aunque no se hubiera confirmado. Ahora conserva la búsqueda y
  la lista aplicadas. Enter o Consultar aplica el borrador. Limpiar filtros
  limpia ambos estados. El estado restaurado distingue borrador y consulta.
- Durante una exportación de varias páginas se podía cambiar la operación con
  el teclado y mezclar filas. La descarga captura operación, vista y filtros
  antes de consultar. Mientras trabaja se bloquean cambios de contexto y foco
  del formulario. Al cerrar un error se recupera la edición y se puede reintentar.

## Mejoras de carga verificables

| Área | Cambio | Evidencia controlada |
| --- | --- | --- |
| Masiva | Pide Personal y Empaques solo donde se utilizan | Resumen/Base/Documentos/Indicadores/Auditoría/Conciliación: 4 a 2 consultas por carga. Recepción: 6 a 4. Listado maestro: 5 a 4. Validación/Configuración: 4, sin cambio. |
| Maestro | Exportar Excel no recarga toda la pantalla; generar listas hace un solo refresco final | Pruebas de descarga y consulta aplicada |
| Dashboard y reportes | Comparte solicitudes idénticas simultáneas del resumen; inicia fuentes independientes a la vez | 4 solicitudes simultáneas del resumen producen 1 petición |
| WMS, Producción, Bodega y Despacho | Una consulta inicial puede aprovechar el arranque pendiente | Se conserva una lectura posterior a cada escritura |
| Inventario/Kardex | Comparte únicamente lecturas iguales en curso, por usuario y sesión | Éxito/error retiran la petición. Las escrituras separan generaciones antes y después, también si falla la respuesta |
| Historial de Recepción | Snapshot y movimientos se piden en paralelo | Ambas fuentes arrancan antes de completar cualquiera |
| Despacho | Sincroniza snapshot, destinatarios y empaques en paralelo | Datos frescos al terminar; errores propagados |
| Seguimiento | Carga Liberados al abrirlo por primera vez | 0 consultas de ese historial mientras está oculto; conserva filtros al volver |
| Planificación de Despacho | Índice por ID en lugar de recorrer todos los artículos por selección | 5.000 filas y 200 selecciones: 980.100 accesos anteriores frente a 5.000, mismo resultado |
| Acceso | Bloquea solicitudes duplicadas con Enter mientras autentica | Un solo envío, campos conservados y reintento tras cerrar el error |

Conductor, Flota, Catálogos y Ciclos se revisaron como consumidores y mediante
sus pruebas. Se conservaron sus mecanismos existentes de lotes, paginación y
preparación cooperativa. No se introdujo una caché persistente ni se cambió la
vigencia de los datos después de guardar.

La suite general detectó además un desbordamiento preexistente de 2,3 px en el
avance de Producción dentro de Despacho. El texto ahora usa el ancho disponible
con Flexible. La prueba de cámara que lo detectó y 33 regresiones de cámara,
Despacho y cargas operativas pasaron después del ajuste.

También se actualizaron pruebas anteriores para usar el selector inline de
destinatario y el flujo vigente de reapertura de kits. Se conservaron las
comprobaciones de búsqueda, dirección, cantidades y snapshots históricos.
Inventario pasó 10/10 y catálogo compartido 8/8. El fallo original de reapertura
se reprodujo igualmente en el HEAD exacto `4a3df70`, sin cambios de aplicación.

El recorrido completo terminó con 837 aprobadas, siete fallos iniciales y una
omitida por un Excel externo no disponible. Los siete casos pasaron al
reejecutarlos tras corregir los dos desbordamientos de Despacho y actualizar
cinco pruebas antiguas.
La ejecución final conjunta de los cuatro archivos que habían fallado y de
cargas operativas terminó con 49/49 aprobadas. Incluye sincronización en
320/360/390 px con texto ampliado, 1440 px y alternancia de Liberados.
El segundo desbordamiento era de 2,7 px a 360 px: el panel de sincronización
reservaba un separador aun sin mensaje. Ahora alinea directamente el botón;
con mensajes conserva la composición vertical en espacios estrechos.

## Verificación antes de publicar

- Seis pruebas nuevas de Maestro: borrador/consulta, timer, paginación, Enter,
  actualizar, XLSX de 1.001 filas, teclado durante descarga, error y recuperación.
- Pruebas de solicitudes compartidas, barreras de escritura, cargas paralelas,
  historial diferido y planificación equivalente. Regresiones de recepción,
  inventario, sincronización y despacho.
- Revisión independiente: 26 comprobaciones adicionales de Dashboard,
  Conductor, Flota, Catálogos, Login y Maestro; móvil/tableta/escritorio y
  estados de carga, error, teclado y recuperación.
- Compilación DEV con proyecto `igfuafcekcpugpmsoqbe`, URL y clave de producción
  excluidas de la conexión efectiva. No se imprimieron credenciales.
- Navegador DEV autenticado: Producción, Bodega, historial de recepción,
  Despacho, sincronización, Por liberar/Liberados y Dashboard/Actualizar.
  Liberados conservó Entregado al alternar vistas. Sin errores de consola.
- Navegador DEV, Maestro: consultar LE34, escribir LE158 sin confirmar,
  conservar resultado34 durante actualización automática y exportar. El XLSX
  descargado contiene exactamente LE34. Confirmar Enter cambia a LE158.

La evidencia temporal permanece en `.dart_tool/verificacion-rendimiento-20261130/`
y `.dart_tool/revision-rendimiento-20261130/`. Las pruebas sintéticas no
acreditan latencia de red real ni todas las combinaciones de datos productivos.
Las reducciones indicadas son peticiones y trabajo evitados, no porcentajes
universales de velocidad. Los recorridos reales fueron de lectura: no se
registraron entregas, recepciones ni movimientos para probar rendimiento.

El análisis general conserva 12 avisos informativos anteriores fuera de los
archivos modificados (estilo/deprecaciones de Conductor y utilidades históricas).
No se ampliaron los cambios para corregirlos. Hallazgo visual menor anterior:
Login puede dejar una franja roja vacía al cerrar un rechazo; el reintento
funciona. Quedó registrado en la revisión independiente.

## Publicación

Pendiente de finalizar las comprobaciones generales y verificar la publicación.
