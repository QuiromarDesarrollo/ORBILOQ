-- Casos sintéticos de generación y reimpresión. Todo se revierte.
BEGIN;
SET LOCAL statement_timeout='30s';
DO $test$
DECLARE op uuid:=gen_random_uuid(); actor uuid; caja uuid; tipo uuid; d jsonb; s jsonb; ids text; version_pend uuid; t text;
BEGIN
 SELECT auth_id INTO STRICT actor FROM public.usuarios WHERE activo AND 'admin'=ANY(coalesce(roles,ARRAY[rol])) AND auth_id IS NOT NULL LIMIT 1;
 INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por) VALUES(op,'PRUEBA PDF 164','PRUEBA',actor);
 INSERT INTO public.masiva_listas(operacion_id,lista) VALUES(op,'72');
 INSERT INTO public.masiva_empaques(nombre,peso_vacio,peso_lleno,largo,ancho,alto,tipo,creado_por) VALUES('PRUEBA PDF 164',1,2,10,10,10,'caja',actor) RETURNING id INTO tipo;
 INSERT INTO public.masiva_cajas(operacion_id,lista,numero,empaque_id,empaque_snapshot,creado_por) VALUES(op,'72',1,tipo,'{}',actor) RETURNING id INTO caja;
 INSERT INTO public.masiva_kits(operacion_id,lista,numero_persona,cedula,nombre,caja_id)
 SELECT op,'72',i,'TEST-'||i,'PERSONA '||i,case when i=1 then caja end FROM generate_series(1,3) i;
 INSERT INTO public.masiva_articulos(kit_id,sku,descripcion,cantidad,validado)
 SELECT id,'ART','PRENDA',2,3-numero_persona FROM public.masiva_kits WHERE operacion_id=op;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 d:=jsonb_build_object('operacion_id',op,'lista','72');

 FOREACH t IN ARRAY ARRAY['lista','rotulo'] LOOP
  s:=public.masiva_ejecutar('documento',d||jsonb_build_object('tipo',t,'vista_pdf','pendientes'));
  SELECT string_agg(k->>'numero_persona',',' ORDER BY k->>'numero_persona') INTO ids FROM jsonb_array_elements(s->'snapshot'->'kits') k;
  IF ids IS DISTINCT FROM '2,3' OR s->'snapshot'->>'vista_pdf' IS DISTINCT FROM 'pendientes' THEN RAISE EXCEPTION 'Contenido pendiente incorrecto'; END IF;
  IF t='lista' THEN version_pend:=(s->>'id')::uuid; END IF;
 END LOOP;
 IF (SELECT fecha_generado IS NOT NULL FROM public.masiva_listas WHERE operacion_id=op AND lista='72') THEN RAISE EXCEPTION 'Pendientes alteró la fecha de emisión'; END IF;

 FOREACH t IN ARRAY ARRAY['lista','rotulo'] LOOP
  s:=public.masiva_ejecutar('documento',d||jsonb_build_object('tipo',t,'vista_pdf','completos'));
  IF jsonb_array_length(s->'snapshot'->'kits')<>1 OR s->'snapshot'->'kits'->0->>'numero_persona' IS DISTINCT FROM '1'
     OR s->'snapshot'->>'vista_pdf' IS DISTINCT FROM 'completos' THEN RAISE EXCEPTION 'Contenido parcial incorrecto'; END IF;
 END LOOP;
 IF (SELECT fecha_generado IS NULL FROM public.masiva_listas WHERE operacion_id=op AND lista='72') THEN RAISE EXCEPTION 'Falta fecha de emisión'; END IF;

 UPDATE public.masiva_articulos a SET validado=0 FROM public.masiva_kits k WHERE k.id=a.kit_id AND k.operacion_id=op;
 UPDATE public.masiva_kits SET caja_id=NULL WHERE operacion_id=op;
 s:=public.masiva_ejecutar('documento',d||'{"tipo":"lista","vista_pdf":"pendientes"}'::jsonb);
 IF jsonb_array_length(s->'snapshot'->'kits')<>3 THEN RAISE EXCEPTION 'Faltan kits sin contenedor'; END IF;
 BEGIN
  PERFORM public.masiva_ejecutar('documento',d||'{"tipo":"lista","vista_pdf":"completos"}'::jsonb);
  RAISE EXCEPTION 'Debió rechazar lista vacía';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'Sin kits completos para descargar.' THEN RAISE; END IF; END;

 UPDATE public.masiva_articulos a SET validado=cantidad FROM public.masiva_kits k WHERE k.id=a.kit_id AND k.operacion_id=op;
 UPDATE public.masiva_kits SET caja_id=caja WHERE operacion_id=op;
 BEGIN
  PERFORM public.masiva_ejecutar('documento',d||'{"tipo":"rotulo","vista_pdf":"pendientes"}'::jsonb);
  RAISE EXCEPTION 'Debió rechazar pendientes vacíos';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'Sin prendas pendientes para descargar.' THEN RAISE; END IF; END;

 s:=public.masiva_ejecutar('documento',d||'{"tipo":"lista"}'::jsonb);
 IF s->'snapshot' ? 'vista_pdf' OR jsonb_array_length(s->'snapshot'->'kits')<>3 THEN RAISE EXCEPTION 'Contrato histórico incorrecto'; END IF;
 IF (SELECT jsonb_array_length(snapshot->'kits') FROM public.masiva_documentos WHERE id=version_pend) IS DISTINCT FROM 2 THEN RAISE EXCEPTION 'Se alteró la versión histórica'; END IF;
 IF (SELECT count(*) FROM public.masiva_documentos WHERE operacion_id=op)<>6 THEN RAISE EXCEPTION 'Documentos inesperados'; END IF;
END $test$;
ROLLBACK;
SELECT 'RPC probada, datos sintéticos revertidos' AS resultado;
