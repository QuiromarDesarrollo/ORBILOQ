// PostgreSQL local desechable; sin red ni datos operativos.
import {PGlite} from '../.dart_tool/sql-test/node_modules/@electric-sql/pglite/dist/index.js';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const db=new PGlite();
const read=p=>readFileSync(p,'utf8').replace(/^\uFEFF/,'').replace(/\r/g,'');
const original=JSON.parse(read('sql/pruebas/tests/fixtures/156_lecturas_antes.json')).funciones;
const masterOriginal=original.find(x=>x.firma.startsWith('masiva_maestro_consultar')).definicion.replace(/\r/g,'');
const summaryOriginal=original.find(x=>x.firma.startsWith('masiva_consultar')).definicion.replace(/\r/g,'');
const masterCandidate = masterOriginal.replace('), por_fecha AS MATERIALIZED(', '), por_fecha AS NOT MATERIALIZED(').replace('BEGIN\n','BEGIN\n -- masiva156_lecturas_agrupadas\n');

const op='15600000-0000-4000-8000-000000000001';
const other='15600000-0000-4000-8000-000000000002';
const actor='00000000-0000-0000-0000-000000000001';
const person='15600000-0000-4000-8000-000000000003';
const kinds=Number(process.env.ORBILOQ_BENCH_KITS??200);
const results=[];
try {
 for(const p of ['tools/test_conductor_fixture.sql','sql/pruebas/114_conductores.sql',
 'sql/pruebas/129_masiva.sql','sql/pruebas/130_masiva_recepcion.sql','sql/pruebas/131_masiva_validacion.sql',
 'sql/pruebas/132_masiva_listado_maestro.sql','sql/pruebas/133_masiva_conciliacion.sql','sql/pruebas/134_masiva_validacion_directa.sql',
 'sql/pruebas/135_masiva_validador_empacador.sql','sql/pruebas/145_empaque_parcial.sql','sql/pruebas/146_masiva_pantallas_admin.sql',
 'sql/pruebas/150_masiva_empaque_lista_completa.sql','sql/pruebas/151_masiva_avance_validacion_lista.sql','sql/pruebas/154_masiva_sector_listado.sql',
 'sql/pruebas/155_masiva_contador_kits_empacados.sql']) await db.exec(read(p));
 await db.exec(`ALTER TABLE public.masiva_listas ADD COLUMN IF NOT EXISTS fecha_generado timestamptz;
 ALTER TABLE public.masiva_cajas ADD COLUMN IF NOT EXISTS empaque_catalogo_id uuid;
 CREATE OR REPLACE VIEW public.masiva_catalogo_empaques AS SELECT * FROM public.masiva_empaques;`);
 await db.exec(masterOriginal);
 await db.exec(summaryOriginal);
 await db.exec(masterOriginal.replace('public.masiva_maestro_consultar(', 'pg_temp.master_original('));
 await db.exec(summaryOriginal.replace('public.masiva_consultar(', 'pg_temp.summary_original('));
 const metaSql=`SELECT oid,proowner,proacl::text,provolatile,prosecdef,proconfig FROM pg_proc WHERE oid=$1::regprocedure`;
 const masterSig='public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)';
 const summarySig='public.masiva_consultar(uuid,text,text,integer,text)';
 const before=[(await db.query(metaSql,[masterSig])).rows[0],(await db.query(metaSql,[summarySig])).rows[0]];
 const migration=read('sql/pruebas/156_optimizar_consultas_lectura.sql');
 const cut=migration.indexOf(" SELECT * INTO v FROM pg_class");
 const patch=migration.slice(0,cut).replace('BEGIN;','').replace("SET LOCAL lock_timeout='500ms';",'').replace("SET LOCAL statement_timeout='25s';",'')+'END $patch$;';
 await db.exec(`INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por) VALUES('0549d201-2e53-46c2-a8e4-ed2decb919bd','MASIVA PRUEBA III 2026','SINTETICA','${actor}');`);
 await assert.rejects(db.exec(patch.replaceAll('0549d201-2e53-46c2-a8e4-ed2decb919bd','15600000-0000-4000-8000-000000000099')),/Operacion de destino no coincide/);
 await db.exec(patch.replace(/\r?\n/g,'\r\n'));
 await db.exec(patch);
 assert.equal((await db.query(`SELECT md5(replace(pg_get_functiondef($1::regprocedure),chr(13),'')) AS hash`,[masterSig])).rows[0].hash,'9555af157d46aa323f56afafe294336b');
 console.log('Parche exacto Masiva e idempotencia aprobados.');
 assert.deepEqual([(await db.query(metaSql,[masterSig])).rows[0],(await db.query(metaSql,[summarySig])).rows[0]],before);
 await db.exec(read('sql/pruebas/tests/154_masiva_sector_listado_test.sql'));
 await db.exec(read('sql/pruebas/tests/155_masiva_contador_kits_empacados_test.sql'));
 console.log('Regresiones Sector154 y contador155 aprobadas.');
 for (const file of ['158_base_maestra_por_columna','159_base_maestra_filtro_individual','160_base_maestra_pagina']) {
  const sql=read('sql/pruebas/'+file+'.sql');
  await db.exec(sql);
  await db.exec(sql);
 }
 assert.deepEqual((await db.query(metaSql,[masterSig])).rows[0],before[0]);
 await db.exec(`BEGIN; SET LOCAL work_mem='2184kB'; SET LOCAL statement_timeout='120s';
 SELECT set_config('request.jwt.claim.sub','${actor}',true);
 INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por) VALUES
 ('${op}','SINTETICA 156','PRUEBA','${actor}'),('${other}','VACIA 156','OTRA','${actor}');
 INSERT INTO public.masiva_personal(id,nombre,creado_por) VALUES('${person}','PERSONA SINTETICA','${actor}');
 INSERT INTO public.masiva_importaciones(operacion_id,tipo,archivo,estado,total_filas,total_lotes,creado_por,confirmado)
 VALUES('${op}','personal','SINTETICO.xlsx','confirmada',${kinds}*4,1,'${actor}','2026-11-29T05:01Z');
 INSERT INTO public.masiva_listas(operacion_id,lista,sector,ciudad,sede,direccion,responsable)
 SELECT '${op}',i::text,CASE WHEN i%3=0 THEN '' WHEN i%3=1 THEN 'TRANSPORTADORA' ELSE 'QUIROMAR' END,
 CASE WHEN i%2=0 THEN 'MEDELLÍN' ELSE 'BOGOTÁ D.C.' END,'SEDE '||i,'DIRECCION '||i,'RESPONSABLE'
 FROM generate_series(1,ceil(${kinds}::numeric/20)::int) i;
 INSERT INTO public.masiva_kits(operacion_id,lista,numero_persona,cedula,nombre,armado,estado,validacion_inicio,validacion_fin)
 SELECT '${op}',ceil(i::numeric/20)::int::text,1+(i-1)%20,'DOC-'||i,'KIT '||i,
 CASE WHEN i%2=0 THEN '2026-11-29T14:00Z'::timestamptz END,
 CASE WHEN i%4=0 THEN 'validado' WHEN i%4=1 THEN 'parcial' ELSE 'pendiente' END,
 CASE WHEN i%4<2 THEN '2026-11-30T04:59Z'::timestamptz END,
 CASE WHEN i%4=0 THEN '2026-11-30T05:01Z'::timestamptz END
 FROM generate_series(1,${kinds}) i;
 INSERT INTO public.masiva_articulos(kit_id,sku,descripcion,cantidad,validado)
 SELECT k.id,'SKU-'||j,'PRENDA ÁRBOL '||j,2,
 CASE WHEN k.estado='validado' THEN 2 WHEN k.estado='parcial' AND j=1 THEN 1 ELSE 0 END
 FROM public.masiva_kits k CROSS JOIN generate_series(1,4) j WHERE k.operacion_id='${op}';
 INSERT INTO public.masiva_base_fuente(operacion_id,articulo_id,importacion_id,datos)
 SELECT '${op}',a.id,(SELECT id FROM public.masiva_importaciones WHERE operacion_id='${op}' AND tipo='personal'),jsonb_build_object('cargo','CARGO','regional','REGIONAL','items_kit',jsonb_build_array(a.sku),'items_lista','TEXTO DE ORIGEN '||repeat('fuente ',12))
 FROM public.masiva_articulos a JOIN public.masiva_kits k ON k.id=a.kit_id WHERE k.operacion_id='${op}';
 INSERT INTO public.masiva_inventario(operacion_id,proveedor,pedido,sku,descripcion,esperado,recibido,validado)
 SELECT '${op}','PROVEEDOR','OC',a.sku,'SINTETICO',100000,50000,sum(a.validado)::int
 FROM public.masiva_articulos a JOIN public.masiva_kits k ON k.id=a.kit_id WHERE k.operacion_id='${op}' GROUP BY a.sku;
 INSERT INTO public.masiva_movimientos(operacion_id,inventario_id,articulo_id,tipo,cantidad,actor_id,creado)
 SELECT '${op}',i.id,a.id,'validacion',a.validado,'${actor}','2026-11-30T05:01Z'
 FROM public.masiva_articulos a JOIN public.masiva_kits k ON k.id=a.kit_id JOIN public.masiva_inventario i ON i.sku=a.sku AND i.operacion_id=k.operacion_id
 WHERE k.operacion_id='${op}' AND a.validado>0;
 INSERT INTO public.masiva_asignaciones(operacion_id,lista,empacador_id,desde,hasta,estado,segundos,ultimo_inicio,creado_por)
 VALUES('${op}','1','${person}',1,10,'finalizado',125.5,NULL,'${actor}'),
 ('${op}','1','${person}',11,15,'en_curso',30,now()-interval '3 minutes','${actor}'),
 ('${op}','1','${person}',16,20,'pausado',10,NULL,'${actor}');
 UPDATE public.masiva_kits SET asignacion_id=(SELECT id FROM public.masiva_asignaciones WHERE operacion_id='${op}' AND desde=1)
 WHERE operacion_id='${op}' AND lista='1' AND numero_persona<=10;
 INSERT INTO public.masiva_asignaciones(operacion_id,lista,empacador_id,desde,hasta,estado,segundos,creado_por)
 SELECT '${op}',lista,'${person}',1,20,'finalizado',100,'${actor}' FROM public.masiva_listas WHERE operacion_id='${op}' AND lista<>'1';
 UPDATE public.masiva_kits k SET asignacion_id=s.id FROM public.masiva_asignaciones s
 WHERE k.operacion_id='${op}' AND k.lista<>'1' AND s.operacion_id=k.operacion_id AND s.lista=k.lista;`);
 const cases=[
 ['listado','',{},1,30,'ultima_validacion',null,null,true],
 ['listado','',{},2,50,'ultima_validacion',null,null,false],
 ['listado','',{'sector':['TRANSPORTADORA']},1,100,'ultima_validacion',null,null,true],
 ['listado','',{'sector':[''],'ciudad':['MEDELLÍN']},1,30,'ultima_validacion',null,null,true],
 ['listado','',{'lista':['1','2']},1,30,'ultima_validacion',null,null,true],
 ['listado','SKU-2',{},1,30,'ultima_validacion',null,null,true],
 ['listado','ninguna',{},1,30,'ultima_validacion',null,null,true],
 ['listado','',{},1,30,'ultima_validacion','2026-11-30','2026-11-30',true],
 ['base','',{},1,30,'fecha_validacion',null,null,true],
 ['base','',{},2,1000,'fecha_validacion',null,null,false],
 ['base','',{'lista':['1'],'sku':['SKU-1']},1,30,'fecha_validacion',null,null,true],
 ['base','',{'sector':[''],'empaque':['']},1,30,'fecha_validacion',null,null,true],
 ['base','ÁRBOL',{},1,30,'fecha_validacion',null,null,true],
 ['base','',{},1,100,'fecha_validacion','2026-11-30','2026-11-30',true],
 ['base','',{},1,30,'fecha_carga','2026-11-30','2026-11-30',true],
 ];
 for(const [i,c] of (process.env.BENCH_ONLY?[]:cases).entries()){
  const p=[op,c[0],c[1],JSON.stringify(c[2]),...c.slice(3)];
  const args='$1::uuid,$2::text,$3::text,$4::jsonb,$5::int,$6::int,$7::text,$8::date,$9::date,$10::boolean';
  const r=(await db.query(`WITH a AS MATERIALIZED(SELECT pg_temp.master_original(${args}) x),b AS MATERIALIZED(SELECT public.masiva_maestro_consultar(${args}) x) SELECT a.x=b.x AS igual,a.x->>'total' AS total FROM a,b`,p)).rows[0];
  assert.equal(r.igual,true,`Caso Maestro ${i}: ${JSON.stringify(c)}`);
  results.push({case:i,vista:c[0],total:r.total,equal:true});
  if (c[0]==='base' && c[8]) {
   const column=Object.keys(c[2])[0] ?? 'sector';
   const single=[...p];
   single[1]='base_filtro:'+column;
   const options=(await db.query(`SELECT public.masiva_maestro_consultar(${args}) AS x`,single)).rows[0].x;
   const full=(await db.query(`SELECT pg_temp.master_original(${args})->'opciones' AS x`,p)).rows[0].x;
   assert.deepEqual(options,{opciones:{[column]:full[column]}});
  }
 }
 for(const vista of (process.env.BENCH_ONLY?[]:['resumen','personal','empaques','asignaciones','inventario','listas','kits','auditoria','documentos','indicadores'])) {
  const r=(await db.query(`SELECT pg_temp.summary_original($1,$2,'',1,'')=public.masiva_consultar($1,$2,'',1,'') AS igual`,[op,vista])).rows[0];
  assert.equal(r.igual,true,`Resumen ${vista}`);
 }
 assert.equal((await db.query(`SELECT pg_temp.summary_original($1)=public.masiva_consultar($1) AS igual`,[other])).rows[0].igual,true);
 const timings=[];
 const variants={original:masterOriginal,final:masterCandidate};
 for(const [label,sql] of Object.entries(variants)) await db.exec(sql.replace('public.masiva_maestro_consultar(',`pg_temp.variant_${label}(`));
 for(const vista of ['listado','base']) for(const opciones of [false,true]) {
  const t=[];
  for(let n=0;n<3;n++) for(const label of (n%2?['final','original']:['original','final'])) {
   const start=performance.now();
   await db.query(`SELECT md5(pg_temp.variant_${label}($1,$2,'','{}',1,30,'',NULL,NULL,$3)::text)`,[op,vista,opciones]);
   t.push({variant:label,ms:Math.round(performance.now()-start)});
  }
  timings.push({vista,opciones,variants:t});
  console.log(JSON.stringify(timings.at(-1)));
 }
 const summaryTimes=[];
 for(const name of ['pg_temp.summary_original','public.masiva_consultar']) {
  const start=performance.now();
  await db.query(`SELECT md5(${name}($1)::text)`,[op]);
  summaryTimes.push({name,ms:Math.round(performance.now()-start)});
 }
 await db.exec('ROLLBACK');
 console.log(JSON.stringify({kits:kinds,cases:results.length,summary_cases:11,timings,summaryTimes}));

} catch(error) {console.error('CANDIDATO:',error.message,error.where??'');process.exitCode=1;}
finally {await db.close();}
