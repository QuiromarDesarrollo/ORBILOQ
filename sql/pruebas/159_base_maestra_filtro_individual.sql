BEGIN;
SET LOCAL lock_timeout='500ms';
SET LOCAL statement_timeout='25s';
DO $parche$
DECLARE f text;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.masiva_operaciones WHERE id='0549d201-2e53-46c2-a8e4-ed2decb919bd' AND nombre='MASIVA PRUEBA III 2026') THEN RAISE EXCEPTION 'Proyecto incorrecto'; END IF;
 f:=replace(pg_get_functiondef('public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)'::regprocedure),chr(13),'');
 IF md5(f)='e7ccde2c54cf15e996aa3d2ab3b12d12' THEN RETURN; END IF;
 IF md5(f)<>'eef62453abfdf114ef90aa161fb89c7e' THEN RAISE EXCEPTION 'Definicion inesperada'; END IF;
 f:=replace(f,$antes$campo_fecha text; respuesta jsonb;$antes$,$nuevo$campo_fecha text; respuesta jsonb; columna_base text;$nuevo$);
 f:=replace(f,$antes$ -- masiva156_lecturas_agrupadas$antes$,$nuevo$ IF starts_with(p_vista,'base_filtro:') THEN
  columna_base:=substr(p_vista,length('base_filtro:')+1);
  p_vista:='base';
 END IF;
 -- masiva156_lecturas_agrupadas$nuevo$);
 f:=replace(f,$antes$    IF p_incluir_opciones THEN$antes$,$nuevo$    IF columna_base IS NOT NULL THEN
      IF NOT columna_base=ANY(campos) THEN RAISE EXCEPTION 'Columna de base desconocida'; END IF;
      SELECT coalesce(string_agg(' AND ' || value,''),'') INTO condicion FROM jsonb_each_text(condiciones) WHERE key<>columna_base;
      consulta:=cabecera || format(' SELECT coalesce(jsonb_agg(valor ORDER BY valor),''[]'') FROM
        (SELECT DISTINCT coalesce(to_jsonb(%I)#>>''{}'','''') AS valor FROM base WHERE %s%s) opciones',columna_base,criterios,condicion);
      EXECUTE consulta INTO respuesta USING p_operacion,fecha_carga,op.cliente,p_buscar,p_desde,p_hasta,p_filtros;
      RETURN jsonb_build_object('opciones',jsonb_build_object(columna_base,respuesta));
    END IF;
    IF p_incluir_opciones THEN$nuevo$);
 f:=replace(f,chr(13),'');
 IF md5(f)<>'e7ccde2c54cf15e996aa3d2ab3b12d12' THEN RAISE EXCEPTION 'Firma candidata incorrecta'; END IF;
 EXECUTE f;
END $parche$;
COMMIT;
SELECT md5(replace(pg_get_functiondef('public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)'::regprocedure),chr(13),'')) AS firma_base;
