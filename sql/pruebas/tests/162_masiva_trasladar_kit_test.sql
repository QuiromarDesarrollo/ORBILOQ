-- Exclusivamente datos sintéticos de esta transacción. Restaurar siempre con ROLLBACK.
BEGIN;
SET LOCAL statement_timeout='30s';
DO $test$
DECLARE actor uuid; op uuid:=gen_random_uuid(); persona uuid:=gen_random_uuid();
 tc uuid:=gen_random_uuid(); tb uuid:=gen_random_uuid();
 k1 uuid:=gen_random_uuid(); k2 uuid:=gen_random_uuid(); k3 uuid:=gen_random_uuid();
 entrada jsonb; salida jsonb; base_kits jsonb; base_articulos jsonb; caja_otra jsonb; id_caja uuid;
BEGIN
 SELECT auth_id INTO STRICT actor FROM public.usuarios WHERE activo AND auth_id IS NOT NULL AND 'admin'=ANY(coalesce(roles,ARRAY[rol])) ORDER BY auth_id LIMIT 1;
 INSERT INTO public.empaques(id,nombre,categoria,largo_cm,ancho_cm,alto_cm,peso_neto_kg,peso_promedio_masiva_kg,activo)
 VALUES(tc,'PRUEBA162 CAJA '||op,'CAJA',40,30,20,0.5,5,true),(tb,'PRUEBA162 BOLSA '||op,'BOLSA',20,15,10,0.1,1,true);
 INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por) VALUES(op,'PRUEBA TRANSACCIONAL 162','PRUEBA AISLADA',actor);
 INSERT INTO public.masiva_personal(id,nombre,creado_por) VALUES(persona,'PRUEBA TRANSACCIONAL 162',actor);
 INSERT INTO public.masiva_listas(operacion_id,lista) VALUES(op,'162');
 INSERT INTO public.masiva_kits(id,operacion_id,lista,numero_persona,cedula,nombre,estado,empacador_id,armado,validacion_inicio,revision_abierta)
 VALUES(k1,op,'162',1,'PRUEBA162-1','PRUEBA1','validado',persona,now(),now(),true),
 (k2,op,'162',2,'PRUEBA162-2','PRUEBA2','validado',persona,now(),now(),true),
 (k3,op,'162',3,'PRUEBA162-3','PRUEBA3','validado',persona,now(),now(),true);
 INSERT INTO public.masiva_articulos(kit_id,sku,descripcion,cantidad,validado)
 SELECT id,'PRUEBA162','PRENDA SINTETICA',1,1 FROM public.masiva_kits WHERE operacion_id=op;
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
 INSERT INTO public.masiva_listas(operacion_id,lista) VALUES(op,'otra');
 INSERT INTO public.masiva_cajas(operacion_id,lista,numero,empaque_catalogo_id,empaque_snapshot,creado_por)
 VALUES(op,'otra',99,tc,caja_otra->'empaque_snapshot',actor);
 entrada:=jsonb_build_object('request_id',gen_random_uuid(),'operacion_id',op,'kit_id',k1,
  'caja_id',id_caja,'caja_destino',8,'caja_destino_id',caja_otra->'id');
 EXECUTE 'SET LOCAL ROLE authenticated';
 salida:=public.masiva_consultar(op,'contenedores_lista','',1,'162')->'filas';
 IF jsonb_array_length(salida)<>2 OR salida->0->>'numero'<>'7' OR salida->1->>'numero'<>'8'
  OR salida->0->>'nombre' IS DISTINCT FROM ('PRUEBA162 BOLSA '||op)
 THEN RAISE EXCEPTION 'Listado de contenedores incorrecto: %',salida; END IF;
 BEGIN
  PERFORM public.masiva_ejecutar('trasladar_kit_contenedor',entrada||jsonb_build_object('caja_destino',99));
  RAISE EXCEPTION 'Aceptó destino ajeno a la lista';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE '%Contenedores de esta lista: 7, 8.%' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.masiva_ejecutar('trasladar_kit_contenedor',entrada||jsonb_build_object('caja_destino',7,'caja_destino_id',id_caja));
  RAISE EXCEPTION 'Aceptó el origen como destino';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'Selecciona un contenedor diferente%' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.masiva_ejecutar('cambiar_tipo_contenedor',jsonb_build_object('operacion_id',op,'kit_id',k1,
    'request_id',gen_random_uuid(),'caja_id',id_caja,'caja',7,'empaque_anterior_id',tb,'empaque_id',tb));
  RAISE EXCEPTION 'Aceptó el mismo tipo';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'Selecciona un tipo de empaque diferente%' THEN RAISE; END IF; END;
 salida:=public.masiva_ejecutar('trasladar_kit_contenedor',entrada);
 IF salida->>'caja'<>'8' OR salida->'empaque_eliminado'<>'null'::jsonb OR salida->'empaque_actual' IS DISTINCT FROM caja_otra
 OR public.masiva_ejecutar('trasladar_kit_contenedor',entrada) IS DISTINCT FROM salida THEN RAISE EXCEPTION 'Traslado o reintento incorrecto'; END IF;
 salida:=public.masiva_ejecutar('trasladar_kit_contenedor',entrada||jsonb_build_object('kit_id',k2,'request_id',gen_random_uuid()));
 IF salida->'empaque_eliminado'->>'id' IS DISTINCT FROM id_caja::text THEN RAISE EXCEPTION 'El origen vacío no quedó registrado'; END IF;
 salida:=public.masiva_ejecutar('cambiar_tipo_contenedor',jsonb_build_object('operacion_id',op,'kit_id',k3,
    'request_id',gen_random_uuid(),'caja_id',caja_otra->'id','caja',8,'empaque_anterior_id',tc,'empaque_id',tb));
 IF salida->>'kits_afectados' IS DISTINCT FROM '3' OR salida->'empaque_actual'->>'empaque_catalogo_id' IS DISTINCT FROM tb::text THEN
  RAISE EXCEPTION 'Tipo colectivo no actualizado'; END IF;
 EXECUTE 'RESET ROLE';
 IF (SELECT count(*) FROM public.masiva_cajas WHERE operacion_id=op)<>2
 OR (SELECT count(*) FROM public.masiva_kits WHERE caja_id=(caja_otra->>'id')::uuid)<>3
 OR EXISTS (SELECT 1 FROM public.masiva_kits k JOIN jsonb_array_elements(base_kits) b ON (b->>'id')::uuid=k.id
   WHERE (to_jsonb(k)-'caja_id') IS DISTINCT FROM (b-'caja_id'))
 OR base_articulos IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.masiva_articulos a JOIN public.masiva_kits k ON k.id=a.kit_id WHERE k.operacion_id=op)
 OR (SELECT count(*) FROM public.masiva_auditoria WHERE operacion_id=op AND accion='trasladar_kit_contenedor')<>2
 THEN RAISE EXCEPTION 'Validaciones, auditoría o contenedores inconsistentes'; END IF;
END $test$;
ROLLBACK;
SELECT 'OK 162: traslado individual, lista y tipo de destino, eliminación del origen vacío, cambio colectivo y validaciones conservadas. Prueba revertida.' AS resultado;
