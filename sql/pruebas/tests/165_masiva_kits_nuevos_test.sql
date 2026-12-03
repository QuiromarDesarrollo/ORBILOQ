-- Casos sintéticos de generación y reimpresión. Todo se revierte.
BEGIN;
SET LOCAL statement_timeout='30s';
DO $test$
DECLARE op uuid:=gen_random_uuid(); actor uuid; caja uuid; tipo uuid; d jsonb; s jsonb; ids text; version_pend uuid; t text;
BEGIN
 SELECT auth_id INTO STRICT actor FROM public.usuarios WHERE activo AND 'admin'=ANY(coalesce(roles,ARRAY[rol])) AND auth_id IS NOT NULL LIMIT 1;
 INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por) VALUES(op,'PRUEBA PDF 165','PRUEBA',actor);
 INSERT INTO public.masiva_listas(operacion_id,lista) VALUES(op,'72');
 INSERT INTO public.masiva_empaques(nombre,peso_vacio,peso_lleno,largo,ancho,alto,tipo,creado_por) VALUES('PRUEBA PDF 165',1,2,10,10,10,'caja',actor) RETURNING id INTO tipo;
 INSERT INTO public.masiva_cajas(operacion_id,lista,numero,empaque_id,empaque_snapshot,creado_por) VALUES(op,'72',1,tipo,'{}',actor) RETURNING id INTO caja;
 INSERT INTO public.masiva_kits(operacion_id,lista,numero_persona,cedula,nombre,caja_id)
 SELECT op,'72',i,'TEST-'||i,'PERSONA '||i,caja FROM generate_series(1,5) i;
 INSERT INTO public.masiva_articulos(kit_id,sku,descripcion,cantidad,validado)
 SELECT id,'ART','PRENDA',2,case when numero_persona<5 then 2 else 1 end FROM public.masiva_kits WHERE operacion_id=op;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 d:=jsonb_build_object('operacion_id',op,'lista','72');


 -- Una versión histórica incluía el kit 5 parcialmente validado en el anexo.
 s:=public.masiva_ejecutar('documento',d||'{"tipo":"lista"}'::jsonb);
 IF jsonb_array_length(s->'snapshot'->'kits')<>5 THEN RAISE EXCEPTION 'Falta el kit histórico parcial'; END IF;
 s:=public.masiva_ejecutar('documento',d||'{"tipo":"lista","vista_pdf":"completos"}'::jsonb);
 version_pend:=(s->>'id')::uuid;
 IF jsonb_array_length(s->'snapshot'->'kits')<>4 THEN RAISE EXCEPTION 'Deben emitirse cuatro kits inicialmente'; END IF;
 s:=public.masiva_ejecutar('documento',d||'{"tipo":"lista","vista_pdf":"pendientes"}'::jsonb);
 UPDATE public.masiva_articulos a SET validado=cantidad FROM public.masiva_kits k WHERE k.id=a.kit_id AND k.operacion_id=op AND k.numero_persona=5;
 s:=public.masiva_ejecutar('documento',d||'{"tipo":"rotulo","vista_pdf":"completos"}'::jsonb);
 s:=public.masiva_ejecutar('documento',d||'{"tipo":"lista","vista_pdf":"nuevos"}'::jsonb);
 IF s->'snapshot'->>'vista_pdf' IS DISTINCT FROM 'nuevos' OR jsonb_array_length(s->'snapshot'->'kits')<>1 OR s->'snapshot'->'kits'->0->>'numero_persona' IS DISTINCT FROM '5' THEN
  RAISE EXCEPTION 'Se esperaba únicamente el kit 5';
 END IF;
 BEGIN
  PERFORM public.masiva_ejecutar('documento',d||'{"tipo":"lista","vista_pdf":"nuevos"}'::jsonb);
  RAISE EXCEPTION 'Se permitió una emisión repetida';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'Todos los kits completos ya tienen lista de empaque.' THEN RAISE; END IF; END;
 IF (SELECT count(*) FROM public.masiva_documentos WHERE operacion_id=op)<>5 OR
    (SELECT jsonb_array_length(snapshot->'kits') FROM public.masiva_documentos WHERE id=version_pend)<>4 THEN
  RAISE EXCEPTION 'Se generó una versión vacía o cambió una versión anterior';
 END IF;
END $test$;
ROLLBACK;
SELECT true AS prueba_cuatro_y_uno;
