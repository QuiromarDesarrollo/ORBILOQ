import {PGlite} from '../.dart_tool/sql-test/node_modules/@electric-sql/pglite/dist/index.js';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const read=f=>readFileSync(f,'utf8');
const db=new PGlite();
try {
 const fixture=JSON.parse(read('sql/pruebas/tests/fixtures/156_lecturas_antes.json'));
 await db.exec(`CREATE ROLE authenticated;CREATE SCHEMA auth;CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
 CREATE TABLE usuarios(id int,auth_id uuid,activo boolean);CREATE TABLE movimientos(id int);CREATE TABLE reservas_despacho(id int);
 CREATE TABLE masiva_operaciones(id uuid,nombre text);INSERT INTO masiva_operaciones VALUES('0549d201-2e53-46c2-a8e4-ed2decb919bd','MASIVA PRUEBA III 2026');
 INSERT INTO usuarios VALUES(1,'00000000-0000-0000-0000-000000000001',true),(2,'00000000-0000-0000-0000-000000000002',false);
 INSERT INTO movimientos SELECT generate_series(1,2001);INSERT INTO reservas_despacho SELECT generate_series(1,2001);
 GRANT SELECT ON usuarios,movimientos,reservas_despacho TO authenticated;GRANT USAGE ON SCHEMA auth TO authenticated;`);
 await db.exec(fixture.helper);
 for(const table of ['usuarios','movimientos','reservas_despacho']) {
  await db.exec(`ALTER TABLE ${table} ENABLE ROW LEVEL SECURITY`);
  await db.exec(table==='reservas_despacho'?`CREATE POLICY leer_reservas ON ${table} FOR SELECT TO authenticated USING(wms_cuenta_activa())`:
   `CREATE POLICY base ON ${table} TO authenticated USING(true) WITH CHECK(true);CREATE POLICY wms_requiere_cuenta_activa ON ${table} AS RESTRICTIVE TO authenticated USING(wms_cuenta_activa()) WITH CHECK(wms_cuenta_activa())`);
 }
 const fingerprint=async()=> (await db.query(`SELECT c.oid,c.relowner,c.relacl::text,c.relrowsecurity,c.relforcerowsecurity FROM pg_class c WHERE c.relname IN('usuarios','movimientos','reservas_despacho') ORDER BY c.relname`)).rows;
 const metadata=await fingerprint();
 const results=async()=>{
  const all=[];
  await db.exec('SET ROLE authenticated');
  for(const actor of ['00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','']) {
   await db.query(`SELECT set_config('request.jwt.claim.sub',$1,false)`,[actor]);
   all.push((await db.query(`SELECT (SELECT count(*) FROM usuarios) AS usuarios,(SELECT count(*) FROM movimientos) AS movimientos,(SELECT count(*) FROM reservas_despacho) AS reservas`)).rows[0]);
  }
  await db.exec('RESET ROLE');return all;
 };
 const before=await results();assert.equal(before[0].movimientos,2001);assert.equal(before[1].movimientos,0);assert.equal(before[2].movimientos,0);
 const migration=read('sql/pruebas/157_optimizar_lectura_cuenta_activa.sql');
 await db.exec(migration.replace(/\r?\n/g,'\r\n'));await db.exec(migration);
 assert.deepEqual(await results(),before);assert.deepEqual(await fingerprint(),metadata);
 await db.exec(`SET ROLE authenticated;SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false)`);
 const plan=(await db.query('EXPLAIN(ANALYZE,FORMAT JSON) SELECT * FROM reservas_despacho')).rows[0]['QUERY PLAN'];
 assert.match(JSON.stringify(plan),/InitPlan/);assert.match(JSON.stringify(plan),/"Actual Loops":1/);
 await db.exec('RESET ROLE');
 await db.exec(`UPDATE usuarios SET activo=false WHERE id=1;SET ROLE authenticated`);
 assert.equal((await db.query('SELECT count(*) AS n FROM movimientos')).rows[0].n,0);
 await db.exec('RESET ROLE;UPDATE usuarios SET activo=true WHERE id=1;SET ROLE authenticated');
 assert.equal((await db.query('SELECT count(*) AS n FROM movimientos')).rows[0].n,2001);
 await db.exec('RESET ROLE');
 const prod=read('sql/produccion/024_optimizar_lectura_cuenta_activa.sql');
 await assert.rejects(db.exec(prod),/Operacion de destino incorrecta/);await db.exec('ROLLBACK');
 console.log('157/024 OK: activa/inactiva/sin sesion, 2001 filas, identidad/ACL/RLS, InitPlan una vez, idempotencia LF/CRLF y guardia de entorno.');
}catch(error){console.error(error.message,error.where??'',error.position,error.query?.slice(Math.max(0,Number(error.position)-100),Number(error.position)+100));process.exitCode=1;}
finally{await db.close();}
