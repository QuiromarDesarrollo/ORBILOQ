-- Casos sinteticos. Ninguna fila queda guardada.
BEGIN;
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION pg_temp.verificar155(c boolean,m text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF c IS DISTINCT FROM true THEN RAISE EXCEPTION 'FALLO 155: %',m; END IF; END $$;
CREATE OR REPLACE FUNCTION pg_temp.huella155() RETURNS text LANGUAGE plpgsql AS $$
DECLARE t text; contenido text; acumulado text:='';
BEGIN
 FOREACH t IN ARRAY ARRAY['masiva_kits','masiva_cajas','masiva_articulos','masiva_inventario',
  'masiva_consumos','masiva_validacion_creditos','masiva_asignaciones','masiva_auditoria','masiva_documentos'] LOOP
  EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(f) ORDER BY to_jsonb(f)::text),''[]'')::text FROM public.%I f',t) INTO contenido;
  acumulado:=acumulado||t||md5(contenido);
 END LOOP;
 RETURN md5(acumulado);
END $$;
DO $test$
DECLARE actor uuid; op uuid:=gen_random_uuid(); otro uuid:=gen_random_uuid(); persona uuid:=gen_random_uuid();
 tipo uuid:=gen_random_uuid(); contenedor uuid; r jsonb; d jsonb; firma text; asig uuid; f jsonb;
BEGIN
 SELECT auth_id INTO STRICT actor FROM public.usuarios WHERE activo AND auth_id IS NOT NULL
 AND 'admin'=ANY(coalesce(roles,ARRAY[rol])) ORDER BY auth_id LIMIT 1;
 INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por)
 VALUES(op,'PRUEBA AISLADA 155','PRUEBA',actor),(otro,'PRUEBA AISLADA 155 OTRA','OTRO',actor);
 INSERT INTO public.masiva_personal(id,nombre,creado_por) VALUES(persona,'PRUEBA AISLADA 155',actor);
 INSERT INTO public.masiva_empaques(id,nombre,peso_vacio,peso_lleno,largo,ancho,alto,tipo,creado_por)
 VALUES(tipo,'PRUEBA AISLADA 155',0.1,5,40,30,20,'caja',actor);
 INSERT INTO public.masiva_listas(operacion_id,lista,sector)
 VALUES(op,'632','SECTOR 155'),(op,'516','SECTOR 155'),(op,'857','SECTOR 155'),
 (op,'ESTADOS','SECTOR 155'),(op,'REGISTRO','OTRO SECTOR'),(op,'VACIA','OTRO SECTOR'),(otro,'632','OTRA OPERACION');
 -- Reproduce las tres listas observadas en produccion, sin copiar datos personales.
 INSERT INTO public.masiva_kits(operacion_id,lista,numero_persona,cedula,nombre,armado,empacador_id,estado)
 SELECT op,l.lista,i,'PRUEBA155-'||l.lista||'-'||i,'KIT SINTETICO',now(),persona,
 CASE WHEN l.lista='516' AND i=37 THEN 'parcial' ELSE 'validado' END
 FROM (VALUES('632',28),('516',37),('857',44)) l(lista,n) CROSS JOIN LATERAL generate_series(1,l.n) i;
 INSERT INTO public.masiva_articulos(kit_id,sku,descripcion,cantidad,validado)
 SELECT id,'PRUEBA155','PRENDA SINTETICA',2,CASE WHEN lista='516' AND numero_persona=37 THEN 1 ELSE 2 END
 FROM public.masiva_kits WHERE operacion_id=op;
 INSERT INTO public.masiva_articulos(kit_id,sku,descripcion,cantidad,validado)
 SELECT id,'PRUEBA155-OTRA','OTRA PRENDA SINTETICA',1,1 FROM public.masiva_kits
 WHERE operacion_id=op AND lista='632' AND numero_persona=1;
 INSERT INTO public.masiva_cajas(operacion_id,lista,numero,empaque_id,empaque_snapshot,creado_por)
 SELECT op,lista,1,tipo,'{"tipo":"caja","peso_lleno":5,"largo":40,"ancho":30,"alto":20}',actor
 FROM public.masiva_listas WHERE operacion_id=op AND lista IN('632','516','857','ESTADOS');
 UPDATE public.masiva_kits k SET caja_id=c.id FROM public.masiva_cajas c WHERE k.operacion_id=op
 AND c.operacion_id=k.operacion_id AND c.lista=k.lista AND k.numero_persona<=CASE k.lista WHEN '632' THEN 27 WHEN '516' THEN 35 WHEN '857' THEN 43 ELSE 0 END;
 INSERT INTO public.masiva_kits(operacion_id,lista,numero_persona,cedula,nombre,armado,empacador_id,estado,caja_id)
 SELECT op,'ESTADOS',i,'PRUEBA155-E-'||i,'KIT SINTETICO',CASE WHEN i IN(2,4) THEN now() END,persona,
 CASE WHEN i=3 OR i=5 THEN 'validado' ELSE 'pendiente' END,
 CASE WHEN i IN(3,4) THEN (SELECT id FROM public.masiva_cajas WHERE operacion_id=op AND lista='ESTADOS') END
 FROM generate_series(1,5) i;
 INSERT INTO public.masiva_articulos(kit_id,sku,descripcion,cantidad,validado)
 SELECT id,'PRUEBA155','PRENDA SINTETICA',2,CASE WHEN numero_persona IN(3,5) THEN 2 ELSE 0 END
 FROM public.masiva_kits WHERE operacion_id=op AND lista='ESTADOS';
 INSERT INTO public.masiva_kits(operacion_id,lista,numero_persona,cedula,nombre)
 SELECT op,'REGISTRO',i,'PRUEBA155-R-'||i,'KIT SINTETICO' FROM generate_series(1,3) i;
 INSERT INTO public.masiva_articulos(kit_id,sku,descripcion,cantidad)
 SELECT id,'PRUEBA155','PRENDA SINTETICA',2 FROM public.masiva_kits WHERE operacion_id=op AND lista='REGISTRO';
 firma:=pg_temp.huella155();
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado');
 SELECT v INTO STRICT f FROM jsonb_array_elements(r->'filas') v WHERE v->>'lista'='632';
 PERFORM pg_temp.verificar155((f->>'kits_empacados')::int=28 AND (f->>'kits_validados')::int=28,'632:28 empacados y28 validados aunque solo27 tengan contenedor');
 PERFORM pg_temp.verificar155(f->>'estado'='EMPAQUE PARCIAL' AND (f->>'cajas')::int=1 AND (f->>'total_piezas')::int=1,'632:estado y bultos conservan su criterio');
 SELECT v INTO STRICT f FROM jsonb_array_elements(r->'filas') v WHERE v->>'lista'='516';
 PERFORM pg_temp.verificar155((f->>'kits_empacados')::int=37 AND (f->>'kits_validados')::int=36,'516:37 empacados y36 validados');
 SELECT v INTO STRICT f FROM jsonb_array_elements(r->'filas') v WHERE v->>'lista'='857';
 PERFORM pg_temp.verificar155((f->>'kits_empacados')::int=44 AND (f->>'kits_validados')::int=44,'857:44 empacados y44 validados');
 SELECT v INTO STRICT f FROM jsonb_array_elements(r->'filas') v WHERE v->>'lista'='ESTADOS';
 PERFORM pg_temp.verificar155((f->>'kits_empacados')::int=3,'Armado sin validar e historico con caja cuentan; ambos una vez; asignado o solo validado no inventan empaque');
 SELECT v INTO STRICT f FROM jsonb_array_elements(r->'filas') v WHERE v->>'lista'='VACIA';
 PERFORM pg_temp.verificar155((f->>'kits_empacados')::int=0 AND (f->>'kits_validados')::int=0,'Lista vacia conserva ceros');
 PERFORM pg_temp.verificar155(r->'opciones'->'kits_empacados' ? '28' AND r->'opciones'->'kits_empacados' ? '44','Facetas usan cantidades nuevas');
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>' {"kits_empacados":["28"],"sector":["SECTOR 155"]}');
 PERFORM pg_temp.verificar155((r->>'total')::int=1 AND r->'filas'->0->>'lista'='632','Filtro combinado numerico y Sector');
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'base',p_filtros=>' {"lista":["632"]}');
 PERFORM pg_temp.verificar155((r->>'total')::int=29 AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'filas') v
 WHERE v->>'validado' IS DISTINCT FROM v->>'cantidad'),'Vista base conserva las29 prendas y validaciones');
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar155(firma=pg_temp.huella155(),'Consultas no escriben datos ni inventario');
 -- Todo a contenedor: Estado COMPLETO conserva su regla anterior.
 UPDATE public.masiva_kits SET caja_id=(SELECT id FROM public.masiva_cajas WHERE operacion_id=op AND lista='632')
 WHERE operacion_id=op AND lista='632' AND caja_id IS NULL;
 EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>' {"lista":["632"]}');
 PERFORM pg_temp.verificar155(r->'filas'->0->>'estado'='COMPLETO' AND (r->'filas'->0->>'kits_empacados')::int=28,'Todos con contenedor:COMPLETO sin doble conteo');
 -- Flujo real: iniciar y pausar no suman; registrar terminados suma antes de validar.
 d:=jsonb_build_object('operacion_id',op,'lista','REGISTRO','empacador_id',persona,'alcance','todos','accion','iniciar','request_id',gen_random_uuid());
 r:=public.masiva_ejecutar('registrar_empaque',d); asig:=(r->>'asignacion_id')::uuid;
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>' {"lista":["REGISTRO"]}');
 PERFORM pg_temp.verificar155((r->'filas'->0->>'kits_empacados')::int=0,'Iniciar tiempo y asignar no cuentan como terminado');
 PERFORM public.masiva_ejecutar('registrar_empaque',jsonb_build_object('operacion_id',op,'lista','REGISTRO','empacador_id',persona,'accion','pausar','asignacion_id',asig,'request_id',gen_random_uuid()));
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>' {"lista":["REGISTRO"]}');
 PERFORM pg_temp.verificar155((r->'filas'->0->>'kits_empacados')::int=0,'Pausar tampoco cuenta');
 PERFORM public.masiva_ejecutar('registrar_empaque',jsonb_build_object('operacion_id',op,'lista','REGISTRO','empacador_id',persona,'accion','registrar','alcance','rango','desde',1,'hasta',3,'request_id',gen_random_uuid()));
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>' {"lista":["REGISTRO"]}');
 PERFORM pg_temp.verificar155((r->'filas'->0->>'kits_empacados')::int=3 AND (r->'filas'->0->>'kits_validados')::int=0,'Terminados cuentan antes de escanear prendas o asignar contenedor');
 EXECUTE 'RESET ROLE';
END $test$;
ROLLBACK;
