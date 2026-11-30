-- Funcion vigente con 152. Solo fixtures sinteticos y ROLLBACK final.
-- Puede ejecutarse en ORBILOQ-DEV sin mover kits ni stock existentes.
BEGIN;
SET LOCAL statement_timeout='60s';
CREATE OR REPLACE FUNCTION pg_temp.verificar152(condicion boolean,mensaje text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF condicion IS DISTINCT FROM true THEN RAISE EXCEPTION 'FALLO 152: %',mensaje; END IF; END $$;
CREATE OR REPLACE FUNCTION pg_temp.huella152() RETURNS text LANGUAGE plpgsql AS $$
DECLARE t text; contenido text; acumulado text:='';
BEGIN
 FOREACH t IN ARRAY ARRAY['masiva_kits','masiva_cajas','masiva_articulos','masiva_inventario',
  'masiva_consumos','masiva_validacion_creditos','masiva_movimientos','masiva_auditoria','masiva_documentos'] LOOP
  EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(f) ORDER BY to_jsonb(f)::text),''[]'')::text FROM public.%I f',t) INTO contenido;
  acumulado:=acumulado||t||md5(contenido);
 END LOOP;
 RETURN md5(acumulado);
END $$;
CREATE OR REPLACE FUNCTION pg_temp.fallar_auditoria152() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF current_setting('orbiloq.test_fallar_auditoria152',true)='si' AND NEW.accion='embalar'
 THEN RAISE EXCEPTION 'Fallo simulado despues del traslado y la eliminacion'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER prueba_atomicidad152 BEFORE INSERT ON public.masiva_auditoria
FOR EACH ROW EXECUTE FUNCTION pg_temp.fallar_auditoria152();
DO $test$
DECLARE actor uuid; op uuid:=gen_random_uuid(); otro_op uuid:=gen_random_uuid(); persona uuid:=gen_random_uuid();
 caja_tipo uuid:=gen_random_uuid(); bolsa_tipo uuid:=gen_random_uuid(); legado_tipo uuid:=gen_random_uuid();
 kit1 uuid:=gen_random_uuid(); kit2 uuid:=gen_random_uuid(); kit3 uuid:=gen_random_uuid(); kit4 uuid:=gen_random_uuid();
 caja1 uuid; caja2 uuid; bolsa3 uuid; original_destino jsonb; original_bolsa jsonb; anterior text;
 salida jsonb; previo jsonb; nuevo jsonb; inventario_antes jsonb; inventario_despues jsonb; contenido_antes jsonb;
 kits_antes jsonb; legado uuid; inv uuid:=gen_random_uuid();
BEGIN
 PERFORM pg_temp.verificar152(position('masiva152_consolidar_empaques' IN pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure))>0,'Falta migracion');
 SELECT auth_id INTO STRICT actor FROM public.usuarios WHERE activo AND auth_id IS NOT NULL
 AND 'admin'=ANY(coalesce(roles,ARRAY[rol])) ORDER BY auth_id LIMIT 1;
 INSERT INTO public.empaques(id,nombre,categoria,largo_cm,ancho_cm,alto_cm,peso_neto_kg,peso_promedio_masiva_kg,activo)
 VALUES(caja_tipo,'PRUEBA 152 CAJA '||op,'CAJA',40,30,20,0.5,5,true),
       (bolsa_tipo,'PRUEBA 152 BOLSA '||op,'BOLSA',20,15,10,0.1,1,true);
 INSERT INTO public.masiva_empaques(id,nombre,peso_vacio,peso_lleno,largo,ancho,alto,tipo,creado_por)
 VALUES(legado_tipo,'PRUEBA 152 LEGADO '||op,0.2,2,20,15,10,'caja',actor);
 INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por)
 VALUES(op,'PRUEBA AISLADA 152','PRUEBA',actor),(otro_op,'PRUEBA AISLADA 152 OTRA','PRUEBA',actor);
 INSERT INTO public.masiva_personal(id,nombre,creado_por) VALUES(persona,'PRUEBA AISLADA 152',actor);
 INSERT INTO public.masiva_listas(operacion_id,lista) VALUES(op,'152'),(op,'OTRA'),(otro_op,'152');
 INSERT INTO public.masiva_kits(id,operacion_id,lista,numero_persona,cedula,nombre,estado,empacador_id,armado,validacion_inicio,revision_abierta)
 VALUES(kit1,op,'152',1,'PRUEBA152-1','PRUEBA 1','parcial',persona,now(),now(),true),
       (kit2,op,'152',2,'PRUEBA152-2','PRUEBA 2','parcial',persona,now(),now(),true),
       (kit3,op,'152',3,'PRUEBA152-3','PRUEBA 3','validado',persona,now(),now(),true),
       (kit4,op,'152',4,'PRUEBA152-4','PRUEBA 4','parcial',persona,now(),now(),true);
 INSERT INTO public.masiva_articulos(kit_id,sku,descripcion,cantidad,validado)
 SELECT id,'PRUEBA152','PRENDA SINTETICA',2,CASE WHEN id=kit3 THEN 2 ELSE 1 END
 FROM public.masiva_kits WHERE operacion_id=op;
 INSERT INTO public.masiva_inventario(id,operacion_id,proveedor,pedido,sku,descripcion,esperado,recibido,validado)
 VALUES(inv,op,'PRUEBA','152','PRUEBA152','PRENDA SINTETICA',10,10,5);
 INSERT INTO public.masiva_consumos(articulo_id,inventario_id,cantidad)
 SELECT id,inv,validado FROM public.masiva_articulos WHERE kit_id IN(kit1,kit2,kit3,kit4);
 INSERT INTO public.masiva_validacion_creditos(articulo_id,actor_id,cantidad)
 SELECT id,actor,validado FROM public.masiva_articulos WHERE kit_id IN(kit1,kit2,kit3,kit4);
 -- Estos contenedores no son objetivo y deben conservarse, incluso vacios.
 INSERT INTO public.masiva_cajas(operacion_id,lista,numero,empaque_catalogo_id,empaque_snapshot,creado_por)
 SELECT o,l,3,caja_tipo,to_jsonb(e),actor FROM public.masiva_catalogo_empaques e,
 (VALUES(op,'OTRA'),(otro_op,'152')) otros(o,l) WHERE e.id=caja_tipo;
 SELECT jsonb_agg(to_jsonb(c) ORDER BY id) INTO contenido_antes FROM public.masiva_cajas c;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit1,'caja',1,'empaque_id',caja_tipo));
 caja1:=(salida->'empaque_actual'->>'id')::uuid;
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit4,'caja',1,'empaque_id',caja_tipo));
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit2,'caja',2,'empaque_id',caja_tipo));
 caja2:=(salida->'empaque_actual'->>'id')::uuid;
 original_destino:=salida->'empaque_actual';
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit3,'caja',3,'empaque_id',bolsa_tipo));
 bolsa3:=(salida->'empaque_actual'->>'id')::uuid;
 original_bolsa:=salida->'empaque_actual';
 previo:=public.masiva_ejecutar('documento',jsonb_build_object('operacion_id',op,'lista','152','tipo','lista'));
 EXECUTE 'RESET ROLE';
 SELECT jsonb_build_object('inventario',to_jsonb(i),'articulos',(SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM public.masiva_articulos a WHERE kit_id IN(kit1,kit2,kit3,kit4)),
 'consumos',(SELECT jsonb_agg(to_jsonb(c) ORDER BY articulo_id) FROM public.masiva_consumos c WHERE inventario_id=inv),
 'creditos',(SELECT jsonb_agg(to_jsonb(c) ORDER BY articulo_id) FROM public.masiva_validacion_creditos c WHERE articulo_id IN(SELECT id FROM public.masiva_articulos WHERE kit_id IN(kit1,kit2,kit3,kit4))))
 INTO inventario_antes FROM public.masiva_inventario i WHERE id=inv;
 SELECT jsonb_agg(to_jsonb(k)-'caja_id'-'revision_abierta' ORDER BY id) INTO kits_antes FROM public.masiva_kits k WHERE operacion_id=op;
 EXECUTE 'SET LOCAL ROLE authenticated';
 PERFORM public.masiva_ejecutar('reabrir',jsonb_build_object('operacion_id',op,'kit_id',kit3,'motivo','Consolidar bolsa en caja existente'));
 PERFORM public.masiva_ejecutar('reabrir',jsonb_build_object('operacion_id',op,'kit_id',kit1,'motivo','Proteger tipo de caja compartida'));
 EXECUTE 'RESET ROLE';
 anterior:=pg_temp.huella152();
 -- Cambiar tipo del mismo contenedor compartido sigue prohibido.
 EXECUTE 'SET LOCAL ROLE authenticated';
 BEGIN
  PERFORM public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit1,'caja',1,'empaque_id',bolsa_tipo));
  RAISE EXCEPTION 'No rechazo tipo incompatible';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM NOT LIKE 'Este contenedor utiliza otro tipo%' THEN RAISE; END IF;
 END;
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar152(anterior=pg_temp.huella152(),'Rechazo no modifica ninguna fila');
 -- Error posterior a DELETE: kit y bolsa deben restaurarse juntos.
 PERFORM set_config('orbiloq.test_fallar_auditoria152','si',true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 BEGIN
  PERFORM public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit3,'caja',2,'empaque_id',caja_tipo));
  RAISE EXCEPTION 'No provoco fallo de auditoria';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM NOT LIKE 'Fallo simulado despues%' THEN RAISE; END IF;
 END;
 EXECUTE 'RESET ROLE';
 PERFORM set_config('orbiloq.test_fallar_auditoria152','no',true);
 PERFORM pg_temp.verificar152(anterior=pg_temp.huella152(),'Fallo posterior revierte traslado, eliminacion y auditoria');
 EXECUTE 'SET LOCAL ROLE authenticated';
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit3,'caja',2,'empaque_id',caja_tipo));
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar152(salida->'empaque_eliminado'=original_bolsa,'Devuelve snapshot de bolsa eliminada');
 PERFORM pg_temp.verificar152(salida->'empaque_actual'=original_destino,'Destino conserva tipo, numero y metadatos');
 PERFORM pg_temp.verificar152(NOT EXISTS(SELECT 1 FROM public.masiva_cajas WHERE id=bolsa3),'Elimina bolsa vacia');
 PERFORM pg_temp.verificar152((SELECT count(*)=2 FROM public.masiva_cajas WHERE operacion_id=op AND lista='152'),'Tres bultos pasan a dos');
 PERFORM pg_temp.verificar152(EXISTS(SELECT 1 FROM public.masiva_kits WHERE id=kit3 AND caja_id=caja2 AND NOT revision_abierta AND estado='validado'),'Guarda y cierra edicion');
 PERFORM pg_temp.verificar152(EXISTS(SELECT 1 FROM public.masiva_auditoria WHERE kit_id=kit3 AND accion='embalar' AND datos->'resultado'->'empaque_eliminado'=original_bolsa AND datos->'resultado'->'empaque_actual'=original_destino),'Auditoria conserva origen eliminado y destino');
 -- Reintento al mismo destino despues de respuesta perdida: no borra destino.
 EXECUTE 'SET LOCAL ROLE authenticated';
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit3,'caja',2,'empaque_id',caja_tipo));
 nuevo:=public.masiva_ejecutar('documento',jsonb_build_object('operacion_id',op,'lista','152','tipo','lista'));
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar152(salida->'empaque_eliminado'='null'::jsonb AND salida->'empaque_actual'=original_destino,'Reintento inocuo');
 PERFORM pg_temp.verificar152(jsonb_array_length(previo->'snapshot'->'empaques')=3 AND jsonb_array_length(nuevo->'snapshot'->'empaques')=2,'Documentos nuevos con dos bultos');
 PERFORM pg_temp.verificar152(EXISTS(SELECT 1 FROM public.masiva_documentos WHERE id=(previo->>'id')::uuid AND snapshot=previo->'snapshot'),'Documento previo inmutable');
 -- Sin reabrir no se permite otro traslado.
 anterior:=pg_temp.huella152();
 EXECUTE 'SET LOCAL ROLE authenticated';
 BEGIN
  PERFORM public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit3,'caja',1,'empaque_id',caja_tipo));
  RAISE EXCEPTION 'No rechazo kit cerrado';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'Reabre el kit%' THEN RAISE; END IF; END;
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar152(anterior=pg_temp.huella152(),'Kit cerrado no cambia datos');
 EXECUTE 'SET LOCAL ROLE authenticated';
 PERFORM public.masiva_ejecutar('reabrir',jsonb_build_object('operacion_id',op,'kit_id',kit4,'motivo','Trasladar desde caja compartida'));
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit4,'caja',2,'empaque_id',caja_tipo));
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar152(salida->'empaque_eliminado'='null'::jsonb AND EXISTS(SELECT 1 FROM public.masiva_cajas WHERE id=caja1),'Conserva origen con otro kit');
 EXECUTE 'SET LOCAL ROLE authenticated';
 PERFORM public.masiva_ejecutar('reabrir',jsonb_build_object('operacion_id',op,'kit_id',kit1,'motivo','Renumerar caja exclusiva'));
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit1,'caja',5,'empaque_id',caja_tipo));
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar152((salida->'empaque_actual'->>'id')::uuid=caja1 AND salida->'empaque_eliminado'='null'::jsonb,'Renumerar conserva registro');
 -- La ultima salida de un origen antes compartido tambien lo elimina.
 EXECUTE 'SET LOCAL ROLE authenticated';
 PERFORM public.masiva_ejecutar('reabrir',jsonb_build_object('operacion_id',op,'kit_id',kit1,'motivo','Consolidar ultimo kit restante'));
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit1,'caja',2,'empaque_id',caja_tipo));
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar152((salida->'empaque_eliminado'->>'id')::uuid=caja1 AND NOT EXISTS(SELECT 1 FROM public.masiva_cajas WHERE id=caja1),'Elimina origen al salir su ultimo kit');
 PERFORM pg_temp.verificar152((SELECT jsonb_agg(to_jsonb(k)-'caja_id'-'revision_abierta' ORDER BY id) FROM public.masiva_kits k WHERE operacion_id=op)=kits_antes,'Conserva identidad, estado, responsables y tiempos de kits');
 SELECT jsonb_build_object('inventario',to_jsonb(i),'articulos',(SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM public.masiva_articulos a WHERE kit_id IN(kit1,kit2,kit3,kit4)),
 'consumos',(SELECT jsonb_agg(to_jsonb(c) ORDER BY articulo_id) FROM public.masiva_consumos c WHERE inventario_id=inv),
 'creditos',(SELECT jsonb_agg(to_jsonb(c) ORDER BY articulo_id) FROM public.masiva_validacion_creditos c WHERE articulo_id IN(SELECT id FROM public.masiva_articulos WHERE kit_id IN(kit1,kit2,kit3,kit4))))
 INTO inventario_despues FROM public.masiva_inventario i WHERE id=inv;
 PERFORM pg_temp.verificar152(inventario_antes=inventario_despues,'Inventario, prendas, cantidades, validaciones, consumos y creditos intactos');
 PERFORM pg_temp.verificar152(NOT EXISTS(SELECT 1 FROM public.masiva_movimientos WHERE operacion_id=op),'No crea movimientos de inventario');
 PERFORM pg_temp.verificar152((SELECT jsonb_agg(to_jsonb(c) ORDER BY id) FROM public.masiva_cajas c WHERE operacion_id=otro_op OR lista='OTRA')=contenido_antes,'Otras listas y operaciones intactas');
 -- Contenedores historicos con FK al catalogo anterior tambien se consolidan.
 INSERT INTO public.masiva_cajas(operacion_id,lista,numero,empaque_id,empaque_snapshot,creado_por)
 SELECT op,'152',9,id,to_jsonb(e),actor FROM public.masiva_empaques e WHERE id=legado_tipo RETURNING id INTO legado;
 EXECUTE 'SET LOCAL ROLE authenticated';
 PERFORM public.masiva_ejecutar('reabrir',jsonb_build_object('operacion_id',op,'kit_id',kit1,'motivo','Destino historico existente'));
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit1,'caja',9,'empaque_id',legado_tipo));
 PERFORM public.masiva_ejecutar('reabrir',jsonb_build_object('operacion_id',op,'kit_id',kit1,'motivo','Consolidar origen historico'));
 salida:=public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit1,'caja',2,'empaque_id',caja_tipo));
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar152((salida->'empaque_eliminado'->>'id')::uuid=legado AND NOT EXISTS(SELECT 1 FROM public.masiva_cajas WHERE id=legado),'Consolidacion compatible con empaques historicos');
 -- La operacion cerrada conserva el empaque y rechaza cualquier traslado.
 UPDATE public.masiva_operaciones SET estado='cerrada' WHERE id=op;
 anterior:=pg_temp.huella152();
 EXECUTE 'SET LOCAL ROLE authenticated';
 BEGIN
  PERFORM public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit3,'caja',2,'empaque_id',caja_tipo));
  RAISE EXCEPTION 'No rechazo operacion cerrada';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'La operación está cerrada%' THEN RAISE; END IF; END;
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar152(anterior=pg_temp.huella152(),'Operacion cerrada no modifica datos');
 PERFORM pg_temp.verificar152(NOT has_function_privilege('anon','public.masiva_ejecutar(text,jsonb)','EXECUTE'),'Anonimo sin acceso');
 anterior:=pg_temp.huella152();
 PERFORM set_config('request.jwt.claim.sub','',true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 BEGIN
  PERFORM public.masiva_ejecutar('embalar',jsonb_build_object('operacion_id',op,'kit_id',kit3,'caja',2,'empaque_id',caja_tipo));
  RAISE EXCEPTION 'No rechazo sesion vacia';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 EXECUTE 'RESET ROLE';
 PERFORM pg_temp.verificar152(anterior=pg_temp.huella152(),'Sin sesion no cambia datos');
END $test$;
ROLLBACK;
SELECT 'OK 152: consolidacion, eliminacion exclusiva del origen vacio, aislamiento, reintento, stock y documentos preservados; fixtures revertidos' AS resultado;
