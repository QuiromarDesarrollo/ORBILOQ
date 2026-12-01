BEGIN;
SET LOCAL lock_timeout='500ms';
SET LOCAL statement_timeout='25s';
DO $parche$
DECLARE f text;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.masiva_operaciones WHERE id='0549d201-2e53-46c2-a8e4-ed2decb919bd' AND nombre='MASIVA PRUEBA III 2026') THEN RAISE EXCEPTION 'Proyecto incorrecto'; END IF;
 f:=replace(pg_get_functiondef('public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)'::regprocedure),chr(13),'');
 IF md5(f)='aa558eae99decad37766c4db77d29ecf' THEN RETURN; END IF;
 IF md5(f)<>'e7ccde2c54cf15e996aa3d2ab3b12d12' THEN RAISE EXCEPTION 'Definicion inesperada'; END IF;
 f:=replace(f,$antes$pagina AS (SELECT * FROM filtrada ORDER BY CASE WHEN lista~'^[0-9]+$' THEN lista::numeric END NULLS LAST,lista,numero_persona,sku LIMIT $8 OFFSET $9),$antes$,$nuevo$claves AS MATERIALIZED (SELECT articulo_id FROM filtrada ORDER BY CASE WHEN lista~'^[0-9]+$' THEN lista::numeric END NULLS LAST,lista,numero_persona,sku LIMIT $8 OFFSET $9),
      pagina AS (SELECT d.* FROM claves clave CROSS JOIN LATERAL ($pagina$ ||
        left(cabecera,-1) || ' AND a.id=clave.articulo_id) SELECT * FROM base OFFSET 0' || $pagina$) d),$nuevo$);
 f:=replace(f,chr(13),'');
 IF md5(f)<>'aa558eae99decad37766c4db77d29ecf' THEN RAISE EXCEPTION 'Firma candidata incorrecta'; END IF;
 EXECUTE f;
END $parche$;
COMMIT;
SELECT md5(replace(pg_get_functiondef('public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)'::regprocedure),chr(13),'')) AS firma_base;
