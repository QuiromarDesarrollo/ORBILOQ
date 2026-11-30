-- Produccion cxrflhgnxvomcvxzugda. Equivalente a DEV 153; requiere 019.
-- Corrige el traslado entre tipos distintos sin modificar contenedores al instalar.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
DO $patch$
DECLARE f text; patron text; nuevo text; anterior pg_catalog.pg_proc; posterior pg_catalog.pg_proc;
BEGIN
 IF nullif(current_setting('app.settings.project_ref',true),'') IS NOT NULL
 AND current_setting('app.settings.project_ref',true)<>'cxrflhgnxvomcvxzugda'
 THEN RAISE EXCEPTION 'Solo produccion ORBILOQ'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.masiva_operaciones
  WHERE id='3dfe3397-261f-4446-b148-657adcabb076' AND nombre='Masiva III 2026')
 THEN RAISE EXCEPTION 'No coincide la base de produccion revisada'; END IF;
 SELECT * INTO anterior FROM pg_catalog.pg_proc WHERE oid='public.masiva_ejecutar(text,jsonb)'::regprocedure;
 f:=replace(pg_get_functiondef(anterior.oid),chr(13),'');
 IF position('masiva153_tipo_destino' IN f)>0 THEN RETURN; END IF;
 IF position('masiva152_consolidar_empaques' IN f)=0 OR position('masiva_admin_pantallas_20261125' IN f)=0
 THEN RAISE EXCEPTION 'Se requiere consolidacion 152 protegida'; END IF;
 patron:=$old$ IF caja.id IS NOT NULL THEN
  IF coalesce(caja.empaque_catalogo_id,caja.empaque_id) IS DISTINCT FROM v_empaque_solicitado THEN$old$;
 patron:=replace(patron,chr(13),'');
 IF (length(f)-length(replace(f,patron,'')))/length(patron)<>1 THEN RAISE EXCEPTION 'Validacion de tipo inesperada'; END IF;
 nuevo:=$new$ IF caja.id IS NOT NULL THEN
  -- masiva153_tipo_destino: trasladar conserva el tipo y snapshot del destino.
  IF v_caja_origen.id IS NOT NULL AND caja.id<>v_caja_origen.id THEN
   v_empaque_solicitado:=coalesce(caja.empaque_catalogo_id,caja.empaque_id);
  END IF;
  IF coalesce(caja.empaque_catalogo_id,caja.empaque_id) IS DISTINCT FROM v_empaque_solicitado THEN$new$;
 EXECUTE replace(f,patron,replace(nuevo,chr(13),''));
 SELECT * INTO posterior FROM pg_catalog.pg_proc WHERE oid=anterior.oid;
 IF (posterior.oid,posterior.proowner,posterior.proacl,posterior.provolatile,posterior.prosecdef,posterior.proconfig)
 IS DISTINCT FROM (anterior.oid,anterior.proowner,anterior.proacl,anterior.provolatile,anterior.prosecdef,anterior.proconfig)
 THEN RAISE EXCEPTION 'Identidad, permisos o configuracion alterados'; END IF;
END $patch$;
NOTIFY pgrst,'reload schema';
COMMIT;
SELECT position('masiva153_tipo_destino' IN pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure))>0 AS aplicado;
