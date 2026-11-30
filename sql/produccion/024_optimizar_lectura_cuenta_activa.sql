-- PREPARADA, NO APLICADA: produccion conserva las tres politicas originales.
-- Intentos abortados por lock_timeout/cancelacion; ver docs/arranque-20261130.md.
-- Evalua la misma comprobacion de cuenta activa una vez por sentencia.
-- No cambia roles, permisos, WITH CHECK, datos, ni configuracion global.
BEGIN;
SET LOCAL lock_timeout='500ms';
SET LOCAL statement_timeout='25s';
DO $patch$
DECLARE t text;n text;p record;a pg_policy;b pg_policy;f pg_proc;
BEGIN
 IF nullif(current_setting('app.settings.project_ref',true),'') IS NOT NULL AND current_setting('app.settings.project_ref',true)<>'cxrflhgnxvomcvxzugda' THEN RAISE EXCEPTION 'Proyecto incorrecto'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.masiva_operaciones WHERE id='3dfe3397-261f-4446-b148-657adcabb076' AND nombre='Masiva III 2026') THEN RAISE EXCEPTION 'Operacion de destino incorrecta'; END IF;
 SELECT * INTO f FROM pg_proc WHERE oid='public.wms_cuenta_activa()'::regprocedure;
 IF f.pronargs<>0 OR f.provolatile<>'s' OR NOT f.prosecdef OR md5(replace(pg_get_functiondef(f.oid),chr(13),''))<>'22ed4e3986b546d43054c2014765043f' THEN RAISE EXCEPTION 'Funcion de acceso inesperada'; END IF;
 FOREACH t IN ARRAY ARRAY['usuarios','movimientos','reservas_despacho'] LOOP
  n:=CASE WHEN t='reservas_despacho' THEN 'leer_reservas' ELSE 'wms_requiere_cuenta_activa' END;
  SELECT * INTO p FROM pg_policies WHERE schemaname='public' AND tablename=t AND policyname=n;
  IF NOT FOUND OR p.roles<>ARRAY['authenticated']::name[] OR p.cmd<>(CASE WHEN t='reservas_despacho' THEN 'SELECT' ELSE 'ALL' END)
   OR p.permissive<>(CASE WHEN t='reservas_despacho' THEN 'PERMISSIVE' ELSE 'RESTRICTIVE' END)
   OR p.with_check IS DISTINCT FROM (CASE WHEN t='reservas_despacho' THEN NULL ELSE 'wms_cuenta_activa()' END)
   OR p.qual NOT IN('wms_cuenta_activa()','( SELECT wms_cuenta_activa() AS wms_cuenta_activa)')
  THEN RAISE EXCEPTION 'Politica inesperada: %',t; END IF;
  SELECT * INTO a FROM pg_policy WHERE polrelid=format('public.%I',t)::regclass AND polname=n;
  IF p.qual='wms_cuenta_activa()' THEN EXECUTE format('ALTER POLICY %I ON public.%I USING ((SELECT public.wms_cuenta_activa()))',n,t); END IF;
  SELECT * INTO b FROM pg_policy WHERE oid=a.oid;
  IF (a.oid,a.polrelid,a.polcmd,a.polroles,a.polpermissive,a.polwithcheck::text) IS DISTINCT FROM (b.oid,b.polrelid,b.polcmd,b.polroles,b.polpermissive,b.polwithcheck::text) THEN RAISE EXCEPTION 'Metadatos de acceso alterados'; END IF;
 END LOOP;
END $patch$;
COMMIT;
SELECT tablename,policyname,qual,with_check FROM pg_policies WHERE schemaname='public' AND ((tablename IN('usuarios','movimientos') AND policyname='wms_requiere_cuenta_activa') OR(tablename='reservas_despacho' AND policyname='leer_reservas')) ORDER BY tablename;
