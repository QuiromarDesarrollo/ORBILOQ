-- Produccion cxrflhgnxvomcvxzugda. Equivalente funcional a DEV 152.
-- Instala la regla; no traslada kits ni elimina contenedores existentes.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
DO $patch$
DECLARE f text; patron text; nuevo text; coincidencias integer;
 anterior pg_catalog.pg_proc; posterior pg_catalog.pg_proc;
BEGIN
 IF nullif(current_setting('app.settings.project_ref',true),'') IS NOT NULL
 AND current_setting('app.settings.project_ref',true)<>'cxrflhgnxvomcvxzugda'
 THEN RAISE EXCEPTION 'Solo produccion ORBILOQ'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.masiva_operaciones
  WHERE id='3dfe3397-261f-4446-b148-657adcabb076' AND nombre='Masiva III 2026')
 THEN RAISE EXCEPTION 'No coincide la base de produccion revisada'; END IF;
 SELECT * INTO anterior FROM pg_catalog.pg_proc WHERE oid='public.masiva_ejecutar(text,jsonb)'::regprocedure;
 f:=replace(pg_get_functiondef(anterior.oid),chr(13),'');
 IF position('masiva152_consolidar_empaques' IN f)>0 THEN RETURN; END IF;
 IF position('masiva148_editar_empaque' IN f)=0 OR position('masiva_admin_pantallas_20261125' IN f)=0
 OR position('FOR UPDATE' IN f)=0 THEN RAISE EXCEPTION 'Se requiere la funcion protegida de 148'; END IF;

 patron:='v_caja_exclusiva boolean;';
 SELECT count(*) INTO coincidencias FROM regexp_matches(f,patron,'g');
 IF coincidencias<>1 THEN RAISE EXCEPTION 'Declaracion inesperada: %',coincidencias; END IF;
 f:=replace(f,patron,'v_caja_exclusiva boolean; v_empaque_eliminado jsonb;');

 patron:=$old$  IF caja.id IS NOT NULL AND caja.id<>v_caja_origen.id AND v_caja_exclusiva
  THEN RAISE EXCEPTION 'Ese numero ya existe. Usa un numero libre para cambiar el contenedor de este kit sin dejar un empaque vacio'; END IF;$old$;
 patron:=replace(patron,chr(13),'');
 IF (length(f)-length(replace(f,patron,'')))/length(patron)<>1 THEN RAISE EXCEPTION 'Regla de origen vacio inesperada'; END IF;
 f:=replace(f,patron,'  -- masiva152_consolidar_empaques: el origen vacio se retira despues del traslado.');

 patron:=' UPDATE public.masiva_kits SET caja_id=caja.id,revision_abierta=false WHERE id=k.id;';
 IF (length(f)-length(replace(f,patron,'')))/length(patron)<>1 THEN RAISE EXCEPTION 'Traslado de kit inesperado'; END IF;
 nuevo:=$new$ UPDATE public.masiva_kits SET caja_id=caja.id,revision_abierta=false WHERE id=k.id;
 -- La operacion, el kit y ambos contenedores siguen bloqueados. No se limpian
 -- otros empaques ni se renumeran contenedores con rotulos ya emitidos.
 IF v_caja_origen.id IS NOT NULL AND v_caja_origen.id<>caja.id THEN
  DELETE FROM public.masiva_cajas c
  WHERE c.id=v_caja_origen.id AND c.operacion_id=operacion AND c.lista=k.lista
   AND NOT EXISTS(SELECT 1 FROM public.masiva_kits otro WHERE otro.caja_id=c.id)
  RETURNING to_jsonb(c) INTO v_empaque_eliminado;
 END IF;$new$;
 nuevo:=replace(nuevo,chr(13),'');
 f:=replace(f,patron,nuevo);

 patron:=$old$'empaque_anterior',anterior,'empaque_actual',to_jsonb(caja),$old$;
 IF (length(f)-length(replace(f,patron,'')))/length(patron)<>1 THEN RAISE EXCEPTION 'Auditoria de empaque inesperada'; END IF;
 f:=replace(f,patron,replace($new$'empaque_anterior',anterior,'empaque_actual',to_jsonb(caja),
  'empaque_eliminado',v_empaque_eliminado,$new$,chr(13),''));
 EXECUTE f;
 SELECT * INTO posterior FROM pg_catalog.pg_proc WHERE oid='public.masiva_ejecutar(text,jsonb)'::regprocedure;
 IF (posterior.oid,posterior.proowner,posterior.proacl,posterior.provolatile,posterior.prosecdef,posterior.proconfig)
 IS DISTINCT FROM (anterior.oid,anterior.proowner,anterior.proacl,anterior.provolatile,anterior.prosecdef,anterior.proconfig)
 THEN RAISE EXCEPTION 'Identidad, permisos o configuracion alterados'; END IF;
END $patch$;
NOTIFY pgrst,'reload schema';
COMMIT;
SELECT position('masiva152_consolidar_empaques' IN pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure))>0 AS aplicado;
