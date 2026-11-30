-- Fixtures sinteticos; toda la prueba se revierte. Requiere 153 / produccion020.
BEGIN;
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION pg_temp.verificar153(c boolean,m text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF c IS DISTINCT FROM true THEN RAISE EXCEPTION 'FALLO 153: %',m; END IF; END $$;
CREATE OR REPLACE FUNCTION pg_temp.huella153() RETURNS text LANGUAGE sql AS $$
 SELECT md5(concat((SELECT jsonb_agg(to_jsonb(k) ORDER BY id) FROM public.masiva_kits k),
 (SELECT jsonb_agg(to_jsonb(c) ORDER BY id) FROM public.masiva_cajas c),
 (SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM public.masiva_auditoria a))) $$;
DO $test$
DECLARE actor uuid; op uuid:=gen_random_uuid(); persona uuid:=gen_random_uuid();
 tc uuid:=gen_random_uuid(); tb uuid:=gen_random_uuid(); tl uuid:=gen_random_uuid();
 k1 uuid:=gen_random_uuid(); k2 uuid:=gen_random_uuid(); k3 uuid:=gen_random_uuid();
 c1 uuid; c2 uuid; c3 uuid; c4 uuid; destino jsonb; origen jsonb; salida jsonb; antes text;
BEGIN
 PERFORM pg_temp.verificar153(position('masiva153_tipo_destino' IN pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure))>0,'Falta migracion153');
 SELECT auth_id INTO STRICT actor FROM public.usuarios WHERE activo AND auth_id IS NOT NULL AND 'admin'=ANY(coalesce(roles,ARRAY[rol])) ORDER BY auth_id LIMIT 1;
 INSERT INTO public.empaques(id,nombre,categoria,largo_cm,ancho_cm,alto_cm,peso_neto_kg,peso_promedio_masiva_kg,activo)
 VALUES(tc,'PRUEBA153 CAJA '||op,'CAJA',40,30,20,0.5,5,true),(tb,'PRUEBA153 BOLSA '||op,'BOLSA',20,15,10,0.1,1,true);
 INSERT INTO public.masiva_empaques(id,nombre,peso_vacio,peso_lleno,largo,ancho,alto,tipo,creado_por)
 VALUES(tl,'PRUEBA153 LEGADO '||op,0.5,5,40,30,20,'caja',actor);
 INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por) VALUES(op,'PRUEBA TRANSACCIONAL 153','PRUEBA AISLADA',actor);
 INSERT INTO public.masiva_personal(id,nombre,creado_por) VALUES(persona,'PRUEBA TRANSACCIONAL 153',actor);
 INSERT INTO public.masiva_listas(operacion_id,lista) VALUES(op,'153');
 INSERT INTO public.masiva_kits(id,operacion_id,lista,numero_persona,cedula,nombre,estado,empacador_id,armado,validacion_inicio,revision_abierta)
 VALUES(k1,op,'153',1,'PRUEBA153-1','PRUEBA1','validado',persona,now(),now(),true),
 (k2,op,'153',2,'PRUEBA153-2','PRUEBA2','validado',persona,now(),now(),true),
 (k3,op,'153',3,'PRUEBA153-3','PRUEBA3','validado',persona,now(),now(),true);
 INSERT INTO public.masiva_articulos(kit_id,sku,descripcion,cantidad,validado)
 SELECT id,'PRUEBA153','PRENDA SINTETICA',1,1 FROM public.masiva_kits WHERE operacion_id=op;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k1,'caja',1,'empaque_id',tc));
 destino:=salida->'empaque_actual'; c1:=(destino->>'id')::uuid;
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k2,'caja',2,'empaque_id',tb));
 origen:=salida->'empaque_actual'; c2:=(origen->>'id')::uuid;
 EXECUTE 'RESET ROLE'; antes:=pg_temp.huella153();
 EXECUTE 'SET LOCAL ROLE authenticated';
 BEGIN
  PERFORM public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k2,'caja',1,'empaque_id',tb));
  RAISE EXCEPTION 'No rechazo traslado sin reabrir';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'Reabre el kit%' THEN RAISE; END IF; END;
 BEGIN
  PERFORM public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k3,'caja',1,'empaque_id',tb));
  RAISE EXCEPTION 'No rechazo asignacion inicial incompatible';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'Este contenedor utiliza otro tipo%' THEN RAISE; END IF; END;
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar153(antes=pg_temp.huella153(),'Rechazos previos no alteran filas');
 EXECUTE 'SET LOCAL ROLE authenticated';
 PERFORM public.masiva_ejecutar('reabrir',jsonb_build_object('operacion_id',op,'kit_id',k2,'motivo','Trasladar bolsa a caja sin cambiar tipo manualmente'));
 -- El cliente conserva tb (bolsa); el destino tiene tc (caja).
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k2,'caja',1,'empaque_id',tb));
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar153(salida->'empaque_actual'=destino AND salida->'empaque_eliminado'=origen,'Adopta caja conservando snapshots y elimina bolsa');
 PERFORM pg_temp.verificar153(NOT EXISTS(SELECT 1 FROM public.masiva_cajas WHERE id=c2) AND EXISTS(SELECT 1 FROM public.masiva_kits WHERE id=k2 AND caja_id=c1 AND estado='validado'),'Traslado completado sin alterar validacion');
 PERFORM pg_temp.verificar153(EXISTS(SELECT 1 FROM public.masiva_auditoria WHERE operacion_id=op AND kit_id=k2 AND accion='embalar' AND datos->'entrada'->>'empaque_id'=tb::text AND datos->'resultado'->'empaque_actual'=destino AND datos->'resultado'->'empaque_eliminado'=origen),'Auditoria distingue tipo enviado del aplicado');
 antes:=pg_temp.huella153();
 EXECUTE 'SET LOCAL ROLE authenticated';
 -- Respuesta perdida: repetir el payload original se rechaza seguro, sin cambiar
 -- el tipo de la caja compartida. Consultar el documento recupera el tipo actual.
 BEGIN
  PERFORM public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k2,'caja',1,'empaque_id',tb));
  RAISE EXCEPTION 'Reintento desactualizado no protegido';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'Reabre el kit%' THEN RAISE; END IF; END;
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar153(antes=pg_temp.huella153(),'Reintento desactualizado no elimina ni modifica nada');
 EXECUTE 'SET LOCAL ROLE authenticated';
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k2,'caja',1,'empaque_id',tc));
 PERFORM public.masiva_ejecutar('reabrir',jsonb_build_object('operacion_id',op,'kit_id',k2,'motivo','Proteger tipo de contenedor compartido'));
 EXECUTE 'RESET ROLE'; antes:=pg_temp.huella153();
 EXECUTE 'SET LOCAL ROLE authenticated';
 BEGIN
  PERFORM public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k2,'caja',1,'empaque_id',tb));
  RAISE EXCEPTION 'No rechazo cambio de tipo compartido';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'Este contenedor utiliza otro tipo%' THEN RAISE; END IF; END;
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar153(antes=pg_temp.huella153(),'Cambio de tipo compartido sigue protegido');
 EXECUTE 'SET LOCAL ROLE authenticated';
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k3,'caja',3,'empaque_id',tb));
 c3:=(salida->'empaque_actual'->>'id')::uuid; destino:=salida->'empaque_actual';
 PERFORM public.masiva_ejecutar('reabrir',jsonb_build_object('operacion_id',op,'kit_id',k1,'motivo','Trasladar caja a bolsa existente'));
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k1,'caja',3,'empaque_id',tc));
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar153(salida->'empaque_actual'=destino AND salida->'empaque_eliminado'='null'::jsonb AND EXISTS(SELECT 1 FROM public.masiva_cajas WHERE id=c1),'Conserva origen compartido y admite traslado inverso');
 INSERT INTO public.masiva_cajas(operacion_id,lista,numero,empaque_id,empaque_snapshot,creado_por)
 SELECT op,'153',4,id,to_jsonb(e),actor FROM public.masiva_empaques e WHERE id=tl RETURNING id INTO c4;
 SELECT to_jsonb(c) INTO destino FROM public.masiva_cajas c WHERE id=c4;
 EXECUTE 'SET LOCAL ROLE authenticated';
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',k2,'caja',4,'empaque_id',tc));
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar153(salida->'empaque_actual'=destino AND (salida->'empaque_eliminado'->>'id')::uuid=c1,'Mismo tipo comercial con ID historico diferente tambien adopta destino');
 PERFORM pg_temp.verificar153(NOT EXISTS(SELECT 1 FROM public.masiva_movimientos WHERE operacion_id=op),'Sin movimientos de inventario');
END $test$;
ROLLBACK;
SELECT 'OK 153: bolsa a caja con tipo de origen, destino intacto, origen vacio retirado, compartidos protegidos, legacy, reapertura y reintento seguros; fixtures revertidos' AS resultado;
