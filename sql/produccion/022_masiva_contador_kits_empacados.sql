-- Produccion cxrflhgnxvomcvxzugda. Equivalente a DEV155: contador de kits empacados.
-- Los kits historicos con contenedor tambien tienen evidencia de empaque.
-- No modifica kits, fechas, inventario, tiempos ni documentos.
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
 SELECT * INTO anterior FROM pg_catalog.pg_proc
 WHERE oid='public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)'::regprocedure;
 f:=replace(pg_get_functiondef(anterior.oid),chr(13),'');
 IF position('masiva155_kits_empacados' IN f)>0 THEN RETURN; END IF;
 IF position('masiva154_sector_listado' IN f)=0 OR position('masiva_admin_pantallas_20261125' IN f)=0
 THEN RAISE EXCEPTION 'Se requiere maestro protegido con Sector 154'; END IF;
 patron:='count(*) FILTER(WHERE k.caja_id IS NOT NULL AND a.validado>0) AS kits_empacados';
 nuevo:='count(*) FILTER(WHERE k.armado IS NOT NULL OR k.caja_id IS NOT NULL) AS kits_empacados,'||chr(10)||
 ' count(*) FILTER(WHERE k.caja_id IS NOT NULL AND a.validado>0) AS kits_con_contenedor';
 IF (length(f)-length(replace(f,patron,'')))/length(patron)<>1 THEN RAISE EXCEPTION 'Contador de kits inesperado'; END IF;
 f:=replace(f,patron,nuevo);
 -- Estado completo conserva la exigencia de contenedores existente.
 patron:='lr.kits_empacados=lr.kits_totales';
 nuevo:='lr.kits_con_contenedor=lr.kits_totales';
 IF (length(f)-length(replace(f,patron,'')))/length(patron)<>1 THEN RAISE EXCEPTION 'Estado de lista inesperado'; END IF;
 f:=replace(f,patron,nuevo);
 f:=regexp_replace(f,'\mBEGIN\M',E'BEGIN\n -- masiva155_kits_empacados\n','i');
 EXECUTE f;
 SELECT * INTO posterior FROM pg_catalog.pg_proc WHERE oid=anterior.oid;
 IF (posterior.oid,posterior.proowner,posterior.proacl,posterior.provolatile,posterior.prosecdef,posterior.proconfig)
 IS DISTINCT FROM (anterior.oid,anterior.proowner,anterior.proacl,anterior.provolatile,anterior.prosecdef,anterior.proconfig)
 THEN RAISE EXCEPTION 'Identidad, permisos o configuracion alterados'; END IF;
END $patch$;
NOTIFY pgrst,'reload schema';
COMMIT;
SELECT position('masiva155_kits_empacados' IN pg_get_functiondef('public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)'::regprocedure))>0 AS aplicado;
