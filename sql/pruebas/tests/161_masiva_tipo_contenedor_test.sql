-- Exclusivamente datos sintéticos de esta transacción. Restaurar siempre con ROLLBACK.
BEGIN;
SET LOCAL statement_timeout='30s';
DO $test$
DECLARE actor uuid; op uuid:=gen_random_uuid(); persona uuid:=gen_random_uuid();
 tc uuid:=gen_random_uuid(); tb uuid:=gen_random_uuid(); tl uuid:=gen_random_uuid();
 k1 uuid:=gen_random_uuid(); k2 uuid:=gen_random_uuid(); k3 uuid:=gen_random_uuid();
 entrada jsonb; salida jsonb; base_kits jsonb; base_articulos jsonb; caja_otra jsonb; id_caja uuid;
BEGIN
 SELECT auth_id INTO STRICT actor FROM public.usuarios WHERE activo AND auth_id IS NOT NULL AND 'admin'=ANY(coalesce(roles,ARRAY[rol])) ORDER BY auth_id LIMIT 1;
 INSERT INTO public.empaques(id,nombre,categoria,largo_cm,ancho_cm,alto_cm,peso_neto_kg,peso_promedio_masiva_kg,activo)
 VALUES(tc,'PRUEBA161 CAJA '||op,'CAJA',40,30,20,0.5,5,true),(tb,'PRUEBA161 BOLSA '||op,'BOLSA',20,15,10,0.1,1,true);
 INSERT INTO public.masiva_empaques(id,nombre,peso_vacio,peso_lleno,largo,ancho,alto,tipo,creado_por)
 VALUES(tl,'PRUEBA161 LEGADO '||op,0.5,5,40,30,20,'caja',actor);
 INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por) VALUES(op,'PRUEBA TRANSACCIONAL 161','PRUEBA AISLADA',actor);
 INSERT INTO public.masiva_personal(id,nombre,creado_por) VALUES(persona,'PRUEBA TRANSACCIONAL 161',actor);
 INSERT INTO public.masiva_listas(operacion_id,lista) VALUES(op,'161');
 INSERT INTO public.masiva_kits(id,operacion_id,lista,numero_persona,cedula,nombre,estado,empacador_id,armado,validacion_inicio,revision_abierta)
 VALUES(k1,op,'161',1,'PRUEBA161-1','PRUEBA1','validado',persona,now(),now(),true),
 (k2,op,'161',2,'PRUEBA161-2','PRUEBA2','validado',persona,now(),now(),true),
 (k3,op,'161',3,'PRUEBA161-3','PRUEBA3','validado',persona,now(),now(),true);
 INSERT INTO public.masiva_articulos(kit_id,sku,descripcion,cantidad,validado)
 SELECT id,'PRUEBA161','PRENDA SINTETICA',1,1 FROM public.masiva_kits WHERE operacion_id=op;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';

 PERFORM public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k1,'caja',7,'empaque_id',tb));
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k2,'caja',7,'empaque_id',tb));
 id_caja:=(salida->'empaque_actual'->>'id')::uuid;
 PERFORM public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k3,'caja',8,'empaque_id',tc));
 EXECUTE 'RESET ROLE';
 SELECT jsonb_agg(to_jsonb(k) ORDER BY k.id) INTO base_kits FROM public.masiva_kits k WHERE operacion_id=op;
 SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) INTO base_articulos FROM public.masiva_articulos a JOIN public.masiva_kits k ON a.kit_id=k.id WHERE k.operacion_id=op;
 SELECT to_jsonb(c) INTO caja_otra FROM public.masiva_cajas c WHERE operacion_id=op AND numero=8;
 entrada:=jsonb_build_object('request_id',gen_random_uuid(),'operacion_id',op,'kit_id',k1,
   'caja_id',id_caja,'caja',7,'empaque_anterior_id',tb,'empaque_id',tc);
 EXECUTE 'SET LOCAL ROLE authenticated';
 BEGIN
  PERFORM public.masiva_ejecutar('cambiar_tipo_contenedor',entrada||jsonb_build_object('caja',8));
  RAISE EXCEPTION 'No rechazó un número obsoleto';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'El contenedor cambió%' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.masiva_ejecutar('cambiar_tipo_contenedor',entrada||jsonb_build_object('empaque_id',gen_random_uuid()));
  RAISE EXCEPTION 'No rechazó un tipo inválido';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'Selecciona un empaque activo%' THEN RAISE; END IF; END;
 salida:=public.masiva_ejecutar('cambiar_tipo_contenedor',entrada);
 IF NOT (salida->'empaque_actual' @>jsonb_build_object('empaque_catalogo_id',tc,'numero',7,'id',id_caja))
  OR salida->'empaque_actual'->'empaque_snapshot'->>'id' IS DISTINCT FROM tc::text
  OR salida->>'kits_afectados' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'Tipo, snapshot o número incorrectos'; END IF;
 IF public.masiva_ejecutar('cambiar_tipo_contenedor',entrada) IS DISTINCT FROM salida THEN RAISE EXCEPTION 'Reintento inconsistente'; END IF;
 BEGIN
  PERFORM public.masiva_ejecutar('cambiar_tipo_contenedor',entrada||jsonb_build_object('request_id',gen_random_uuid()));
  RAISE EXCEPTION 'No rechazó un tipo de origen obsoleto';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'El contenedor cambió%' THEN RAISE; END IF; END;
 EXECUTE 'RESET ROLE';
 IF base_kits IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(k) ORDER BY k.id) FROM public.masiva_kits k WHERE operacion_id=op)
  OR base_articulos IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.masiva_articulos a JOIN public.masiva_kits k ON a.kit_id=k.id WHERE k.operacion_id=op)
  OR caja_otra IS DISTINCT FROM (SELECT to_jsonb(c) FROM public.masiva_cajas c WHERE operacion_id=op AND numero=8)
  OR (SELECT count(*) FROM public.masiva_cajas WHERE operacion_id=op)<>2
  OR EXISTS (SELECT 1 FROM public.masiva_movimientos WHERE operacion_id=op)
  OR (SELECT count(*) FROM public.masiva_auditoria WHERE operacion_id=op AND accion='cambiar_tipo_contenedor')<>1
 THEN RAISE EXCEPTION 'Se alteraron los kits, prendas, otro contenedor, inventario o auditoría'; END IF;
END $test$;
ROLLBACK;
SELECT 'OK 161: cambio conjunto, mismo número, kits y validaciones intactos, reintento único, datos de prueba revertidos' AS resultado;
