// PostgreSQL local desechable; sin red ni datos operativos.
import {PGlite} from '../.dart_tool/sql-test/node_modules/@electric-sql/pglite/dist/index.js';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const db=new PGlite();
const read=p=>readFileSync(p,'utf8').replace(/\r/g,'');
const metadata=JSON.parse(read('sql/pruebas/tests/fixtures/156_lecturas_antes.json'));
const migration=read('sql/pruebas/156_optimizar_consultas_lectura.sql');
const viewPatch='DO $patch$ DECLARE f text;v pg_class;w pg_class;BEGIN\n'+migration.slice(migration.indexOf(' SELECT * INTO v FROM pg_class'),migration.indexOf('END $patch$;'))+'END $patch$;';
const rpcPatch=migration.slice(migration.indexOf('CREATE OR REPLACE FUNCTION public.wms_snapshot_lectura()'),migration.indexOf("NOTIFY pgrst,'reload schema';"));
const definition=n=>metadata.vistas.find(v=>v.nombre===n).definicion.replace(/\r/g,'');
const actor='00000000-0000-0000-0000-000000000001';
const inactive='00000000-0000-0000-0000-000000000002';
const total=1501;
try {
 await db.exec(`CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role BYPASSRLS;
 CREATE SCHEMA auth; CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
 $$SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
 GRANT USAGE ON SCHEMA auth TO authenticated,anon; GRANT EXECUTE ON FUNCTION auth.uid() TO authenticated,anon;
 CREATE TABLE usuarios(auth_id uuid PRIMARY KEY,activo boolean);
 INSERT INTO usuarios VALUES('${actor}',true),('${inactive}',false);
 CREATE TABLE ordenes_produccion(id uuid PRIMARY KEY,numero_op text,cliente text,fecha_esperada_produccion date,fecha_esperada_logistica date);
 CREATE TABLE items_orden(id uuid PRIMARY KEY,orden_id uuid,codigo text,descripcion text,talla text,cantidad_pedida int,oc text,observacion text,
 admin_fecha_entrega_activa boolean,admin_fecha_entrega date,admin_eliminado_en timestamptz);
 CREATE TABLE movimientos(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),item_orden_id uuid,tipo text,cantidad int,fecha timestamptz,admin_correccion_id uuid,ubicacion_id uuid);
 CREATE TABLE ubicaciones(id uuid PRIMARY KEY,codigo text);
 CREATE TABLE lotes(id uuid PRIMARY KEY,numero text,operario_nombre text,fecha_envio timestamptz);
 CREATE TABLE lote_items(id uuid PRIMARY KEY,lote_id uuid,item_orden_id uuid,cantidad_enviada int,cantidad_recibida int,estado text,novedad text,fecha_recepcion timestamptz,ubicacion_destino_id uuid,origen text,recibido_por text);
 CREATE TABLE reservas_despacho(despacho_id uuid,item_id uuid,ubicacion_id uuid,cantidad int);
 CREATE TABLE inventario_transferencias(id uuid,solicitud uuid,item_id uuid,ubicacion_id uuid,cliente text,ficha text,cantidad int,motivo text,actor uuid,fecha timestamptz);
 CREATE TABLE inventario_reversiones(transferencia uuid,cantidad int);
 CREATE TABLE inventario_despachos(transferencia uuid,despacho_id uuid,cantidad int,cancelado boolean);
 CREATE TABLE despachos_oc(id uuid,fase text);
 CREATE TABLE inventario_excel_eliminaciones(transferencia uuid);
 CREATE TABLE inventario_estantes_origen(transferencia uuid,ubicacion_origen uuid);`);
 await db.exec(metadata.helper);
 for(const name of ['inventario_saldos','vista_kardex','vista_stock_ubicacion_detalle','vista_lote_items_detalle']) {
  await db.exec(`CREATE VIEW public.${name} AS ${definition(name)}`);
  const options=metadata.vistas.find(v=>v.nombre===name).options;
  if(options?.includes('security_invoker=true')) await db.exec(`ALTER VIEW public.${name} SET(security_invoker=true)`);
 }
 await db.exec(`GRANT SELECT ON ALL TABLES IN SCHEMA public TO authenticated;
 REVOKE ALL ON FUNCTION public.wms_cuenta_activa() FROM PUBLIC,anon;
 GRANT EXECUTE ON FUNCTION public.wms_cuenta_activa() TO authenticated;
 DO $$DECLARE t text; BEGIN FOREACH t IN ARRAY ARRAY['usuarios','ordenes_produccion','items_orden','lotes','lote_items','ubicaciones'] LOOP
 EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY cuenta ON public.%I TO authenticated USING ((SELECT public.wms_cuenta_activa()))',t);
 END LOOP; END$$;
 INSERT INTO ubicaciones VALUES('00000000-0000-0000-0000-000000000010','A'),('00000000-0000-0000-0000-000000000011','B');
 INSERT INTO ordenes_produccion SELECT ('15600000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid,'OP-'||i,'PRUEBA',date '2026-11-25',date '2026-12-01' FROM generate_series(1,${total}) i;
 INSERT INTO items_orden SELECT id,id,'COD-'||numero_op,'PRENDA','M',10,'OC','NOTA',false,NULL,NULL FROM ordenes_produccion;
 INSERT INTO movimientos(item_orden_id,tipo,cantidad,fecha,ubicacion_id)
 SELECT io.id,t.tipo,t.cantidad,'2026-11-25T15:00Z'::timestamptz+t.n*interval '1 hour','00000000-0000-0000-0000-000000000010'
 FROM items_orden io CROSS JOIN (VALUES('entrega_produccion',10,1),('recepcion',8,2),('despacho',3,3),('despacho',-1,4),('devolucion_produccion',1,5),('liberacion_no_conforme',1,6),('envio_aliado',1,7),('liberacion_aliado',1,8),('ajuste_faltante_entrega',1,9)) t(tipo,cantidad,n);
 INSERT INTO lotes SELECT id,'LOTE-'||numero_op,'PERSONA','2026-11-25T15:00Z' FROM ordenes_produccion;
 INSERT INTO lote_items SELECT id,id,id,10,8,'en_transito','NOTA','2026-11-26T15:00Z','00000000-0000-0000-0000-000000000010','normal','PERSONA' FROM items_orden;
 INSERT INTO reservas_despacho SELECT gen_random_uuid(),id,'00000000-0000-0000-0000-000000000010',2 FROM items_orden LIMIT 3;
 UPDATE items_orden SET admin_fecha_entrega_activa=true,admin_fecha_entrega='2026-11-29' WHERE codigo='COD-OP-1';`);
 const before=(await db.query('SELECT jsonb_agg(to_jsonb(k) ORDER BY item_orden_id) AS datos FROM public.vista_kardex k')).rows[0].datos;
 const beforeMeta=(await db.query(`SELECT oid,relowner,relacl::text,reloptions FROM pg_class WHERE oid='public.vista_kardex'::regclass`)).rows[0];
 const start=performance.now();
 await db.query(`SELECT md5(jsonb_agg(to_jsonb(k) ORDER BY item_orden_id)::text) FROM public.vista_kardex k`);
 const oldMs=Math.round(performance.now()-start);
 await db.exec(viewPatch.replace(/\r?\n/g,'\r\n'));
 await db.exec(viewPatch);
 assert.deepEqual((await db.query('SELECT jsonb_agg(to_jsonb(k) ORDER BY item_orden_id) AS datos FROM public.vista_kardex k')).rows[0].datos,before);
 assert.deepEqual((await db.query(`SELECT oid,relowner,relacl::text,reloptions FROM pg_class WHERE oid='public.vista_kardex'::regclass`)).rows[0],beforeMeta);
 const newStart=performance.now();
 await db.query(`SELECT md5(jsonb_agg(to_jsonb(k) ORDER BY item_orden_id)::text) FROM public.vista_kardex k`);
 const newMs=Math.round(performance.now()-newStart);
 const newView=(await db.query(`SELECT pg_get_viewdef('public.vista_kardex'::regclass,true) AS sql`)).rows[0].sql;

 await db.exec(rpcPatch);
 await db.exec(`REVOKE ALL ON FUNCTION public.wms_snapshot_lectura() FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.wms_snapshot_lectura() TO authenticated,service_role;
 SET ROLE authenticated; SELECT set_config('request.jwt.claim.sub','${actor}',false);`);
 const result=(await db.query(`SELECT public.wms_snapshot_lectura()::jsonb AS datos`)).rows[0].datos;
 assert.equal(result.kardex.length,total);
 assert.equal(result.lote_items.length,total);
 assert.equal(result.stock.length,total);
 assert.equal(result.reservas.length,3);
 const expected=(await db.query(`SELECT jsonb_build_object(
 'version',1,
 'kardex',(SELECT jsonb_agg(to_jsonb(k) ORDER BY numero_op DESC NULLS LAST,codigo DESC NULLS LAST) FROM vista_kardex k),
 'stock',(SELECT jsonb_agg(to_jsonb(s)) FROM vista_stock_ubicacion_detalle s),
 'lote_items',(SELECT jsonb_agg(to_jsonb(l) ORDER BY fecha_envio DESC NULLS LAST) FROM vista_lote_items_detalle l),
 'reservas',(SELECT jsonb_agg(jsonb_build_object('item_id',r.item_id,'cantidad',r.cantidad,'ubicacion',CASE WHEN u.id IS NULL THEN NULL ELSE jsonb_build_object('codigo',u.codigo) END) ORDER BY r.despacho_id DESC NULLS LAST,r.item_id DESC NULLS LAST,r.ubicacion_id DESC NULLS LAST) FROM reservas_despacho r LEFT JOIN ubicaciones u ON u.id=r.ubicacion_id)) AS datos`)).rows[0].datos;
 assert.deepEqual(result,expected);
 await db.query(`SELECT set_config('request.jwt.claim.sub',$1,false)`,[inactive]);
 await assert.rejects(db.query('SELECT public.wms_snapshot_lectura()'),e=>e.code==='42501');
 await db.exec('RESET ROLE; SET ROLE anon');
 await assert.rejects(db.query('SELECT public.wms_snapshot_lectura()'),e=>e.code==='42501');
 await db.exec('RESET ROLE');
 const checksum=(await db.query('SELECT md5(pg_get_viewdef(\'public.vista_kardex\'::regclass,true)) AS hash')).rows[0].hash;
 const report={filas:total,igualdad_kardex:true,igualdad_snapshot:true,sin_corte_1000:true,inactivo_denegado:true,anon_denegado:true,oid_acl_options_preservados:true,before_ms:oldMs,after_ms:newMs,view_after_md5:checksum};

 console.log(JSON.stringify(report));
} catch(error){console.error('WMS CANDIDATO:',error.message,error.where??'');process.exitCode=1;}
finally{await db.close();}
