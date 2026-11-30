-- Produccion cxrflhgnxvomcvxzugda. Equivalente a DEV 154: Sector y filtros globales.
-- Reutiliza masiva_listas.sector, guardado al importar Excel. Sin cambios de datos.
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
 IF position('masiva154_sector_listado' IN f)>0 THEN RETURN; END IF;
 IF position('masiva_admin_pantallas_20261125' IN f)=0 OR position('jsonb_each(p_filtros)' IN f)=0
 THEN RAISE EXCEPTION 'Se requiere maestro protegido con filtros globales'; END IF;
 patron:=$old$'estado','lista','cliente','ciudad','sede','direccion','responsable'$old$;
 nuevo:=$new$'estado','lista','cliente','ciudad','sede','sector','direccion','responsable'$new$;
 IF (length(f)-length(replace(f,patron,'')))/length(patron)<>1 THEN RAISE EXCEPTION 'Campos del listado inesperados'; END IF;
 f:=replace(f,patron,nuevo);
 patron:=$old$'ciudad',l.ciudad,'sede',l.sede,'direccion',l.direccion$old$;
 nuevo:=$new$'ciudad',l.ciudad,'sede',l.sede,'sector',l.sector,'direccion',l.direccion$new$;
 IF (length(f)-length(replace(f,patron,'')))/length(patron)<>1 THEN RAISE EXCEPTION 'Fila del listado inesperada'; END IF;
 f:=replace(f,patron,nuevo);
 patron:='l.lista,op.cliente,l.ciudad,l.sede,l.direccion,l.responsable';
 nuevo:='l.lista,op.cliente,l.ciudad,l.sede,l.sector,l.direccion,l.responsable';
 IF (length(f)-length(replace(f,patron,'')))/length(patron)<>1 THEN RAISE EXCEPTION 'Busqueda del listado inesperada'; END IF;
 f:=replace(f,patron,nuevo);
 f:=regexp_replace(f,'\mBEGIN\M',E'BEGIN\n -- masiva154_sector_listado\n','i');
 EXECUTE f;
 SELECT * INTO posterior FROM pg_catalog.pg_proc WHERE oid=anterior.oid;
 IF (posterior.oid,posterior.proowner,posterior.proacl,posterior.provolatile,posterior.prosecdef,posterior.proconfig)
 IS DISTINCT FROM (anterior.oid,anterior.proowner,anterior.proacl,anterior.provolatile,anterior.prosecdef,anterior.proconfig)
 THEN RAISE EXCEPTION 'Identidad, permisos o configuracion alterados'; END IF;
END $patch$;
NOTIFY pgrst,'reload schema';
COMMIT;
SELECT position('masiva154_sector_listado' IN pg_get_functiondef('public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)'::regprocedure))>0 AS aplicado;
