// Desde la raiz; PostgreSQL embebido desechable, sin red ni datos operativos.
import { PGlite } from '../.dart_tool/sql-test/node_modules/@electric-sql/pglite/dist/index.js';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const db = new PGlite();
const read = file => readFileSync(file, 'utf8').replace(/^\uFEFF/, '');
try {
  for (const file of ['tools/test_conductor_fixture.sql','sql/pruebas/114_conductores.sql',
    'sql/pruebas/129_masiva.sql','sql/pruebas/130_masiva_recepcion.sql',
    'sql/pruebas/131_masiva_validacion.sql','sql/pruebas/132_masiva_listado_maestro.sql',
    'sql/pruebas/133_masiva_conciliacion.sql','sql/pruebas/146_masiva_pantallas_admin.sql']) await db.exec(read(file));
  const signature = 'public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)';
  const metadata = async () => (await db.query('SELECT oid,proowner,proacl::text,provolatile,prosecdef,proconfig FROM pg_proc WHERE oid=$1::regprocedure',[signature])).rows[0];
  const before = await metadata();
  const original = (await db.query('SELECT pg_get_functiondef($1::regprocedure) f',[signature])).rows[0].f;
  const migration = read('sql/pruebas/154_masiva_sector_listado.sql');
  await db.exec(migration.replace(/\r?\n/g,'\r\n'));
  const definition = (await db.query('SELECT pg_get_functiondef($1::regprocedure) f',[signature])).rows[0].f;
  await db.exec(migration);
  assert.equal((await db.query('SELECT pg_get_functiondef($1::regprocedure) f',[signature])).rows[0].f,definition);
  assert.deepEqual(await metadata(),before);
  // Promocion exacta: primero rechazar la base equivocada, luego comparar la
  // funcion resultante con DEV. La identidad productiva es un fixture local.
  const production = read('sql/produccion/021_masiva_sector_listado.sql');
  await assert.rejects(db.exec(production), /No coincide la base de produccion revisada/);
  await db.exec('ROLLBACK');
  await db.exec(`INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por)
    SELECT '3dfe3397-261f-4446-b148-657adcabb076','Masiva III 2026','FIXTURE',auth_id
    FROM public.usuarios WHERE activo AND auth_id IS NOT NULL LIMIT 1`);
  // Volver a la definicion anterior para ensayar todos los reemplazos de 021.
  await db.exec(original);
  await db.exec(production.replace(/\r?\n/g,'\r\n'));
  assert.equal((await db.query('SELECT pg_get_functiondef($1::regprocedure) f',[signature])).rows[0].f,definition);
  await db.exec(production);
  assert.deepEqual(await metadata(),before);
  await db.exec(`INSERT INTO public.masiva_listas(operacion_id,lista,sector,ciudad)
    VALUES('3dfe3397-261f-4446-b148-657adcabb076','001','TRANSPORTADORA','CIUDAD TEST')`);
  await db.exec(read('sql/produccion/021_masiva_sector_listado_verificar.sql'));
  await db.exec(`DELETE FROM public.masiva_listas WHERE operacion_id='3dfe3397-261f-4446-b148-657adcabb076'`);
  await db.exec(`DELETE FROM public.masiva_operaciones WHERE id='3dfe3397-261f-4446-b148-657adcabb076'`);
  await db.exec(read('sql/pruebas/tests/154_masiva_sector_listado_test.sql'));
  assert.equal((await db.query('SELECT count(*)::int n FROM public.masiva_operaciones')).rows[0].n,0);
  console.log('154/021 OK: equivalencia DEV/produccion, guardia de identidad, idempotencia LF/CRLF, identidad/permisos, importacion real por RPC, Sector y facetas globales, paginacion/combinaciones, base y solo lectura. Fixtures revertidos.');
} catch (error) {
  console.error('154 ERROR:',error.message,error.where ?? '');
  process.exitCode=1;
} finally { await db.close(); }
