// PostgreSQL local desechable. No red ni datos operativos.
import { PGlite } from '../.dart_tool/sql-test/node_modules/@electric-sql/pglite/dist/index.js';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const db = new PGlite();
const read = f => readFileSync(f,'utf8').replace(/^\uFEFF/,'');
const signature = 'public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)';
const metadata = async () => (await db.query('SELECT oid,proowner,proacl::text,provolatile,prosecdef,proconfig FROM pg_proc WHERE oid=$1::regprocedure',[signature])).rows[0];
const definition = async () => (await db.query('SELECT pg_get_functiondef($1::regprocedure) f',[signature])).rows[0].f;
try {
  for (const file of ['tools/test_conductor_fixture.sql','sql/pruebas/114_conductores.sql',
    'sql/pruebas/129_masiva.sql','sql/pruebas/130_masiva_recepcion.sql','sql/pruebas/131_masiva_validacion.sql',
    'sql/pruebas/132_masiva_listado_maestro.sql','sql/pruebas/133_masiva_conciliacion.sql',
    'sql/pruebas/134_masiva_validacion_directa.sql','sql/pruebas/135_masiva_validador_empacador.sql',
    'sql/pruebas/145_empaque_parcial.sql','sql/pruebas/146_masiva_pantallas_admin.sql',
    'sql/pruebas/150_masiva_empaque_lista_completa.sql','sql/pruebas/151_masiva_avance_validacion_lista.sql',
    'sql/pruebas/154_masiva_sector_listado.sql']) await db.exec(read(file));
  const before = await metadata();
  const original = await definition();
  const migration = read('sql/pruebas/155_masiva_contador_kits_empacados.sql');
  await db.exec(migration.replace(/\r?\n/g,'\r\n'));
  const patched = await definition();
  await db.exec(migration);
  assert.equal(await definition(),patched);
  assert.deepEqual(await metadata(),before);
  await db.exec(read('sql/pruebas/tests/155_masiva_contador_kits_empacados_test.sql'));
  assert.equal((await db.query('SELECT count(*)::int n FROM public.masiva_operaciones')).rows[0].n,0);
  await db.exec(read('sql/pruebas/tests/154_masiva_sector_listado_test.sql'));
  const production=read('sql/produccion/022_masiva_contador_kits_empacados.sql');
  await assert.rejects(db.exec(production),/No coincide la base de produccion revisada/);
  await db.exec('ROLLBACK');
  await db.exec(`INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por)
    SELECT '3dfe3397-261f-4446-b148-657adcabb076','Masiva III 2026','FIXTURE',auth_id
    FROM public.usuarios WHERE activo AND auth_id IS NOT NULL LIMIT 1`);
  await db.exec(original);
  await db.exec(production.replace(/\r?\n/g,'\r\n'));
  await db.exec(production);
  assert.equal(await definition(),patched,'DEV155 y produccion022 instalan la misma funcion');
  assert.deepEqual(await metadata(),before);
  await db.exec(read('sql/pruebas/tests/155_masiva_contador_kits_empacados_test.sql'));
  await db.exec(`DELETE FROM public.masiva_operaciones WHERE id='3dfe3397-261f-4446-b148-657adcabb076'`);
  assert.equal((await db.query('SELECT count(*)::int n FROM public.masiva_operaciones')).rows[0].n,0);
  console.log('155/022 OK: equivalencia DEV/produccion, casos632/516/857, empaque antes de validar, historicos, sin doble conteo, estados/bultos, filtros, registro por RPC, datos intactos, idempotencia LF/CRLF y permisos; fixtures revertidos.');
} catch (error) { console.error('155 ERROR:',error.message,error.where ?? ''); process.exitCode=1; }
finally { await db.close(); }
