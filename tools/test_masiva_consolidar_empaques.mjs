// Desde la raiz; PostgreSQL embebido desechable, sin red ni datos operativos.
// Reutiliza PGlite instalado en .dart_tool/sql-test (igual que test_admin_sql).
import { PGlite } from '../.dart_tool/sql-test/node_modules/@electric-sql/pglite/dist/index.js';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const db = new PGlite();
const read = file => readFileSync(file, 'utf8').replace(/^\uFEFF/, '');
try {
  for (const file of ['tools/test_conductor_fixture.sql', 'sql/pruebas/114_conductores.sql',
    'sql/pruebas/129_masiva.sql', 'sql/pruebas/130_masiva_recepcion.sql',
    'sql/pruebas/131_masiva_validacion.sql', 'sql/pruebas/132_masiva_listado_maestro.sql',
    'sql/pruebas/133_masiva_conciliacion.sql', 'sql/pruebas/134_masiva_validacion_directa.sql',
    'sql/pruebas/135_masiva_validador_empacador.sql']) await db.exec(read(file));
  // Carga las definiciones reales del catalogo; omite dependencias de Despacho
  // que no participan en Masiva. 136 reemplaza la funcion v92 completa.
  const table = read('sql/pruebas/065_empaques_despacho.sql').match(/CREATE TABLE public\.empaques \([\s\S]*?REVOKE ALL ON public\.empaques FROM PUBLIC,anon,authenticated;/)?.[0];
  const v92 = read('sql/pruebas/092_peso_por_empaque.sql').match(/CREATE OR REPLACE FUNCTION public\.admin_empaque_guardar_v92[\s\S]*?END \$\$;/)?.[0];
  assert.ok(table && v92, 'Definiciones reales del catalogo disponibles');
  await db.exec(table);
  await db.exec('ALTER TABLE public.empaques ALTER COLUMN peso_bruto_kg DROP NOT NULL;');
  await db.exec(v92);
  for (const file of ['sql/pruebas/136_masiva_catalogo_compartido.sql',
    'sql/pruebas/145_empaque_parcial.sql', 'sql/pruebas/146_masiva_pantallas_admin.sql',
    'sql/pruebas/147_masiva_resumen_indicadores_admin.sql',
    'sql/pruebas/148_masiva_editar_empaque.sql', 'sql/pruebas/150_masiva_empaque_lista_completa.sql',
    'sql/pruebas/151_masiva_avance_validacion_lista.sql']) await db.exec(read(file));
  const metadata = async () => (await db.query(`SELECT oid,proacl::text,prosecdef,proconfig
    FROM pg_proc WHERE oid='public.masiva_ejecutar(text,jsonb)'::regprocedure`)).rows[0];
  const before = await metadata();
  const original = (await db.query("SELECT pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure) f")).rows[0].f;
  const migration = read('sql/pruebas/152_masiva_consolidar_empaques.sql');
  // El portapapeles de Windows convierte LF en CRLF incluso dentro de $body$.
  // Ensayar ambos formatos evita depender del editor usado para desplegar.
  await db.exec(migration.replace(/\r?\n/g, '\r\n'));
  assert.deepEqual(await metadata(), before, 'Preserva identidad, permisos y configuracion');
  const definition = (await db.query("SELECT pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure) f")).rows[0].f;
  await db.exec(migration);
  assert.equal((await db.query("SELECT pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure) f")).rows[0].f, definition);
  await db.exec(read('sql/pruebas/tests/152_masiva_consolidar_empaques_test.sql'));
  assert.equal((await db.query('SELECT count(*)::int n FROM public.masiva_operaciones')).rows[0].n, 0);
  console.log('152 OK: 3 a 2 bultos, origen compartido, tipos, renumeracion, reintento, aislamiento, documentos versionados, auditoria, inventario intacto, rollback y permisos. Fixtures revertidos; migracion idempotente.');
  // Ensayar el archivo exacto de produccion sobre la version previa, aislada.
  await db.exec(original);
  const production = read('sql/produccion/019_masiva_consolidar_empaques.sql');
  await assert.rejects(db.exec(production), /No coincide la base de produccion revisada/);
  await db.exec('ROLLBACK;');
  await db.exec(`INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por)
    VALUES('3dfe3397-261f-4446-b148-657adcabb076','Masiva III 2026','IDENTIDAD SINTETICA LOCAL',
    '00000000-0000-0000-0000-000000000001');`);
  await db.exec(production.replace(/\r?\n/g, '\r\n'));
  assert.equal((await db.query("SELECT pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure) f")).rows[0].f, definition, 'Produccion instala exactamente la funcion probada en DEV');
  assert.deepEqual(await metadata(), before);
  await db.exec(production);
  assert.equal((await db.query("SELECT pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure) f")).rows[0].f, definition);
  await db.exec(read('sql/pruebas/tests/152_masiva_consolidar_empaques_test.sql'));
  assert.equal((await db.query('SELECT count(*)::int n FROM public.masiva_operaciones')).rows[0].n, 1);
  console.log('019 OK: guardia de produccion, equivalencia exacta con DEV152, permisos, LF/CRLF, repeticion y regresion funcional completa en PostgreSQL local desechable.');
  const original152 = (await db.query("SELECT pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure) f")).rows[0].f;
  const correction = read('sql/pruebas/153_masiva_tipo_destino.sql');
  await db.exec(correction.replace(/\r?\n/g, '\r\n'));
  const definition153 = (await db.query("SELECT pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure) f")).rows[0].f;
  await db.exec(correction);
  assert.equal((await db.query("SELECT pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure) f")).rows[0].f, definition153);
  assert.deepEqual(await metadata(), before);
  await db.exec(read('sql/pruebas/tests/152_masiva_consolidar_empaques_test.sql'));
  await db.exec(read('sql/pruebas/tests/153_masiva_tipo_destino_test.sql'));
  await db.exec(original152);
  const production020 = read('sql/produccion/020_masiva_tipo_destino.sql');
  await db.exec(production020.replace(/\r?\n/g, '\r\n'));
  await db.exec(production020);
  assert.equal((await db.query("SELECT pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure) f")).rows[0].f, definition153, 'DEV153 y produccion020 equivalentes');
  assert.deepEqual(await metadata(), before);
  await db.exec(read('sql/pruebas/tests/153_masiva_tipo_destino_test.sql'));
  console.log('153/020 OK: destino conserva tipo y snapshot; traslado entre tipos distintos, origen compartido/exclusivo, legacy, reapertura, nuevo empaque y reintento desactualizado protegidos; idempotencia, LF/CRLF y permisos.');
  await db.exec(`INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por)
    VALUES('0549d201-2e53-46c2-a8e4-ed2decb919bd','MASIVA PRUEBA III 2026','IDENTIDAD SINTETICA LOCAL','00000000-0000-0000-0000-000000000001');`);
  let previous;
  for (const file of ['sql/pruebas/161_masiva_tipo_contenedor.sql','sql/produccion/028_masiva_tipo_contenedor.sql']) {
    await db.exec(definition153);
    await db.exec(read(file));
    await db.exec(read(file));
    const actual = (await db.query("SELECT pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure) f")).rows[0].f;
    if (previous) assert.equal(actual, previous);
    previous = actual;
    assert.deepEqual(await metadata(), before);
    await db.exec(read('sql/pruebas/tests/161_masiva_tipo_contenedor_test.sql'));
    await db.exec(read('sql/pruebas/tests/153_masiva_tipo_destino_test.sql'));
  }
  console.log('161/028 OK: cambio conjunto, bloqueo de datos obsoletos, reintentos y preservación de validación y traslado individual.');
  const readDefinition = async () => (await db.query("SELECT pg_get_functiondef('public.masiva_consultar(uuid,text,text,integer,text)'::regprocedure) f")).rows[0].f;
  const originalRead = await readDefinition();
  for (const file of ['sql/pruebas/162_masiva_trasladar_kit.sql','sql/produccion/029_masiva_trasladar_kit.sql']) {
    await db.exec(previous);
    await db.exec(originalRead);
    await db.exec(read(file));
    await db.exec(read(file));
    assert.deepEqual(await metadata(), before);
    await db.exec(read('sql/pruebas/tests/162_masiva_trasladar_kit_test.sql'));
    await db.exec(read('sql/pruebas/tests/161_masiva_tipo_contenedor_test.sql'));
  }
  console.log('162/029 OK: dos botones, traslado entre contenedores existentes, mismo tipo bloqueado, validaciones y listas aisladas.');
} catch (error) {
  console.error('152 ERROR:', error.message, error.where ?? '');
  process.exitCode = 1;
} finally { await db.close(); }
