-- Importacion sintetica por RPC, consultas y ROLLBACK. Solo ORBILOQ-DEV.
BEGIN;
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION pg_temp.verificar154(c boolean,m text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF c IS DISTINCT FROM true THEN RAISE EXCEPTION 'FALLO 154: %',m; END IF; END $$;
CREATE OR REPLACE FUNCTION pg_temp.huella154() RETURNS text LANGUAGE plpgsql AS $$
DECLARE tabla text; datos text; acumulado text:='';
BEGIN
 FOREACH tabla IN ARRAY ARRAY['masiva_operaciones','masiva_importaciones','masiva_importacion_lotes',
  'masiva_listas','masiva_kits','masiva_articulos','masiva_base_fuente','masiva_movimientos','masiva_auditoria'] LOOP
  EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(f) ORDER BY to_jsonb(f)::text),''[]'')::text FROM public.%I f',tabla) INTO datos;
  acumulado:=acumulado||tabla||md5(datos);
 END LOOP;
 RETURN md5(acumulado);
END $$;
DO $test$
DECLARE actor uuid; op uuid; imp uuid; otro uuid:=gen_random_uuid(); filas jsonb; r jsonb; antes text;
BEGIN
 SELECT auth_id INTO STRICT actor FROM public.usuarios WHERE activo AND auth_id IS NOT NULL
 AND 'admin'=ANY(coalesce(roles,ARRAY[rol])) ORDER BY auth_id LIMIT 1;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 SELECT jsonb_agg(jsonb_build_object('lista',lpad(i::text,3,'0'),'numero_persona',1,
  'cedula','PRUEBA154-'||i,'nombre','PERSONA SINTETICA '||i,'sku','PRUEBA154','descripcion','PRENDA SINTETICA',
  'cantidad',1,'ciudad',CASE WHEN i%2=0 THEN 'Medellin' ELSE 'Bogota' END,'sede','SEDE SINTETICA',
  'sector',CASE WHEN i<=31 THEN 'TRANSPORTADORA' WHEN i<=36 THEN 'HOTELES-PISCILAGO' ELSE '' END,
  'fuente','{}'::jsonb,'hoja_origen','Prueba154','fila_origen',i+1) ORDER BY i)
 INTO filas FROM generate_series(1,37) i;
 EXECUTE 'SET LOCAL ROLE authenticated';
 op:=(public.masiva_ejecutar('crear_operacion','{"nombre":"PRUEBA TRANSACCIONAL 154","cliente":"CLIENTE SINTETICO"}')->>'id')::uuid;
 imp:=(public.masiva_ejecutar('iniciar_importacion',jsonb_build_object('operacion_id',op,'tipo','personal',
  'archivo','prueba-sector154.xlsx','total_filas',37,'total_lotes',1))->>'importacion_id')::uuid;
 PERFORM public.masiva_ejecutar('cargar_lote',jsonb_build_object('importacion_id',imp,'indice',0,'filas',filas));
 PERFORM public.masiva_ejecutar('confirmar_importacion',jsonb_build_object('importacion_id',imp));
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar154((SELECT count(*)=37 FROM public.masiva_base_fuente WHERE operacion_id=op),'Conserva fuente Excel por articulo');
 PERFORM pg_temp.verificar154(NOT EXISTS(SELECT 1 FROM public.masiva_base_fuente b JOIN public.masiva_articulos a ON a.id=b.articulo_id
  JOIN public.masiva_kits k ON k.id=a.kit_id JOIN public.masiva_listas l ON l.operacion_id=k.operacion_id AND l.lista=k.lista
  WHERE k.operacion_id=op AND b.datos->>'sector' IS DISTINCT FROM l.sector),'Sector importado coincide con la lista');
 INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por) VALUES(otro,'PRUEBA TRANSACCIONAL 154 AISLAMIENTO','OTRO',actor);
 INSERT INTO public.masiva_listas(operacion_id,lista,sector) VALUES(otro,'001','NO FILTRAR OTRA OPERACION');
 antes:=pg_temp.huella154();
 EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado');
 PERFORM pg_temp.verificar154((r->>'total')::integer=37 AND jsonb_array_length(r->'filas')=30,'Pagina normal y total global conservados');
 PERFORM pg_temp.verificar154(NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'filas') f WHERE f->>'sector' IS DISTINCT FROM 'TRANSPORTADORA'),'Columna muestra sector de la importacion');
 PERFORM pg_temp.verificar154(r->'opciones'->'sector' ? 'HOTELES-PISCILAGO' AND r->'opciones'->'sector' ? '', 'Faceta incluye fuera de pagina y vacios');
 PERFORM pg_temp.verificar154(NOT (r->'opciones'->'sector' ? 'NO FILTRAR OTRA OPERACION'),'Aisla facetas por operacion');
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>'{"sector":["HOTELES-PISCILAGO"]}');
 PERFORM pg_temp.verificar154((r->>'total')::integer=5 AND jsonb_array_length(r->'filas')=5,'Filtro global devuelve cinco listas fuera de pagina inicial');
 PERFORM pg_temp.verificar154(NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'filas') f WHERE f->>'sector'<>'HOTELES-PISCILAGO'),'Filtro exacto por Sector');
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>'{"sector":["TRANSPORTADORA","HOTELES-PISCILAGO"]}');
 PERFORM pg_temp.verificar154((r->>'total')::integer=36,'Multiseleccion OR dentro de Sector');
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>'{"sector":[""]}');
 PERFORM pg_temp.verificar154((r->>'total')::integer=1 AND r->'filas'->0->>'lista'='037','Sin registrar filtra vacios');
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>'{"sector":["HOTELES-PISCILAGO"],"ciudad":["Bogota"]}');
 PERFORM pg_temp.verificar154((r->>'total')::integer=2,'Combina Sector y Ciudad con AND');
 PERFORM pg_temp.verificar154(jsonb_array_length(r->'opciones'->'sector')=3,'Faceta propia conserva alternativas bajo los otros filtros');
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>'{"sector":["TRANSPORTADORA"]}',p_pagina=>2);
 PERFORM pg_temp.verificar154((r->>'total')::integer=31 AND jsonb_array_length(r->'filas')=1 AND r->'filas'->0->>'lista'='031','Pagina posterior mantiene filtro');
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_buscar=>'HOTELES-PISCILAGO');
 PERFORM pg_temp.verificar154((r->>'total')::integer=5,'Busqueda global incluye Sector');
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>'{"sector":["HOTELES-PISCILAGO"]}',p_incluir_opciones=>false);
 PERFORM pg_temp.verificar154(r->'opciones'='{}'::jsonb AND (r->>'total')::integer=5,'Consulta sin facetas mantiene filtro');
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'base',p_filtros=>'{"sector":["HOTELES-PISCILAGO"]}');
 PERFORM pg_temp.verificar154((r->>'total')::integer=5 AND r->'filas'->0->>'sector'='HOTELES-PISCILAGO','Base de datos maestra conserva su contrato');
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar154(antes=pg_temp.huella154(),'Todas las consultas son de solo lectura');
 PERFORM pg_temp.verificar154(NOT has_function_privilege('anon','public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)','EXECUTE'),'No amplia acceso anonimo');
 PERFORM set_config('request.jwt.claim.sub','',true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 BEGIN
  PERFORM public.masiva_maestro_consultar(p_operacion=>op,p_filtros=>'{"sector":["TRANSPORTADORA"]}');
  RAISE EXCEPTION 'No rechazo consulta sin sesion';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 EXECUTE 'RESET ROLE';
END $test$;
ROLLBACK;
SELECT 'OK154: origen importado, Sector visible, filtros globales y combinados, multiseleccion, vacios, paginas, base, busqueda, permisos y solo lectura; fixtures revertidos' AS resultado;
