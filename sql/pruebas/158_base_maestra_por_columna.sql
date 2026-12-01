BEGIN;
SET LOCAL lock_timeout='500ms';
SET LOCAL statement_timeout='25s';
DO $parche$
DECLARE f text;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.masiva_operaciones WHERE id='0549d201-2e53-46c2-a8e4-ed2decb919bd' AND nombre='MASIVA PRUEBA III 2026') THEN RAISE EXCEPTION 'Proyecto incorrecto'; END IF;
 f:=replace(pg_get_functiondef('public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)'::regprocedure),chr(13),'');
 IF md5(f)='eef62453abfdf114ef90aa161fb89c7e' THEN RETURN; END IF;
 IF md5(f)<>'9555af157d46aa323f56afafe294336b' THEN RAISE EXCEPTION 'Definicion inesperada'; END IF;
 f:=replace(f,' WITH kits AS MATERIALIZED(',$fragmento$ IF p_vista='base' THEN
  DECLARE
    cabecera text := $base$WITH base AS NOT MATERIALIZED (
      SELECT k.id AS kit_id,
        a.id AS articulo_id,
        $2::timestamptz AS fecha_carga,
        $3::text AS cliente,
        k.lista AS lista,
        k.numero_persona AS numero_persona,
        coalesce(b.datos->>'ciudad',l.ciudad) AS ciudad,
        coalesce(b.datos->>'sede',l.sede) AS sede,
        coalesce(b.datos->>'sector',l.sector) AS sector,
        coalesce(b.datos->>'unidad',l.unidad) AS unidad,
        coalesce(b.datos->>'direccion',l.direccion) AS direccion,
        coalesce(b.datos->>'lider',l.responsable) AS responsable,
        k.cedula AS cedula,
        k.nombre AS nombre,
        a.sku AS sku,
        a.descripcion AS descripcion,
        c.empaque_snapshot->>'nombre' AS empaque,
        c.numero AS numero_contenedor,
        a.cantidad AS cantidad,
        a.validado AS validado,
        CASE WHEN a.validado=a.cantidad THEN 'VALIDADO' WHEN a.validado>0 THEN 'PARCIAL' ELSE 'PENDIENTE' END AS estado,
        (SELECT u.nombre FROM public.usuarios u WHERE u.auth_id=(SELECT x.actor_id FROM public.masiva_movimientos x WHERE a.validado>0 AND x.articulo_id=a.id ORDER BY x.creado DESC LIMIT 1)) AS validador,
        p.nombre AS empacador,
        (SELECT x.creado FROM public.masiva_movimientos x WHERE a.validado>0 AND x.articulo_id=a.id ORDER BY x.creado DESC LIMIT 1) AS fecha_validacion,
        NULL::text AS transportadora,
        NULL::text AS placa_guia,
        coalesce((SELECT x.datos->'entrada'->>'motivo' FROM public.masiva_auditoria x WHERE x.kit_id=k.id AND x.accion IN ('corregir','reabrir','reiniciar_validacion') AND (x.accion<>'corregir' OR x.datos->'entrada'->>'articulo_id'=a.id::text) ORDER BY x.creado DESC,x.id DESC LIMIT 1),'') AS motivo_modificacion,
        b.datos->>'logistica' AS logistica,
        b.datos->>'entrega' AS entrega,
        b.datos->>'unidad_directiva' AS unidad_directiva,
        b.datos->>'gerencia' AS gerencia,
        b.datos->>'cargo' AS cargo,
        b.datos->>'prenda' AS prenda,
        b.datos->>'regional' AS regional,
        b.datos->>'departamento' AS departamento,
        b.datos->'items_kit' AS items_kit,
        b.datos->'items_lista' AS items_lista,
        b.datos->'items_direccion' AS items_direccion
      FROM public.masiva_kits k
      JOIN public.masiva_articulos a ON a.kit_id=k.id
      JOIN public.masiva_listas l ON l.operacion_id=k.operacion_id AND l.lista=k.lista
      LEFT JOIN public.masiva_personal p ON p.id=k.empacador_id
      LEFT JOIN public.masiva_cajas c ON c.id=k.caja_id
      LEFT JOIN public.masiva_base_fuente b ON b.articulo_id=a.id
      WHERE k.operacion_id=$1$base$;
    criterios text := 'true';
    condiciones jsonb := '{}';
    campo text;
    condicion text;
    opciones_sql text := '';
    consulta text;
  BEGIN
    IF p_buscar<>'' THEN cabecera := cabecera || $buscar$ AND position(lower($4) IN lower(concat_ws(' ',$3,k.lista,k.numero_persona,
   coalesce(b.datos->>'ciudad',l.ciudad),coalesce(b.datos->>'sede',l.sede),coalesce(b.datos->>'sector',l.sector),
   coalesce(b.datos->>'unidad',l.unidad),coalesce(b.datos->>'direccion',l.direccion),coalesce(b.datos->>'lider',l.responsable),
   k.cedula,k.nombre,a.sku,a.descripcion,p.nombre,(SELECT u.nombre FROM public.usuarios u WHERE u.auth_id=(SELECT x.actor_id FROM public.masiva_movimientos x WHERE a.validado>0 AND x.articulo_id=a.id ORDER BY x.creado DESC LIMIT 1)),c.empaque_snapshot->>'nombre',
   b.datos->>'logistica',b.datos->>'entrega',b.datos->>'unidad_directiva',b.datos->>'gerencia',b.datos->>'cargo',
   b.datos->>'prenda',b.datos->>'regional',b.datos->>'departamento')))>0$buscar$; END IF;
    cabecera := cabecera || ')';
    IF p_desde IS NOT NULL THEN criterios := criterios || format(' AND (%I AT TIME ZONE ''America/Bogota'')::date >= $5',campo_fecha); END IF;
    IF p_hasta IS NOT NULL THEN criterios := criterios || format(' AND (%I AT TIME ZONE ''America/Bogota'')::date <= $6',campo_fecha); END IF;
    FOR campo IN SELECT key FROM jsonb_each(p_filtros) WHERE jsonb_array_length(value)>0 LOOP
      -- Las claves están limitadas a campos aprobados arriba. Todos los valores son parámetros.
      condicion := format('($7->%L) ? coalesce(to_jsonb(%I)#>>''{}'','''')',campo,campo);
      IF campo='lista' THEN condicion := 'lista = ANY(ARRAY(SELECT jsonb_array_elements_text($7->''lista'')))'; END IF;
      condiciones := condiciones || jsonb_build_object(campo,condicion);
    END LOOP;
    IF p_incluir_opciones THEN
      FOREACH campo IN ARRAY campos LOOP
        SELECT coalesce(string_agg(' AND ' || value,''),'') INTO condicion FROM jsonb_each_text(condiciones) WHERE key<>campo;
        opciones_sql := opciones_sql || CASE WHEN opciones_sql='' THEN '' ELSE ' UNION ALL ' END ||
          format('SELECT %L AS campo,coalesce(jsonb_agg(valor ORDER BY valor),''[]'') AS valores FROM (SELECT DISTINCT coalesce(to_jsonb(%I)#>>''{}'','''') AS valor FROM base WHERE %s%s) valores_distintos',campo,campo,criterios,condicion);
      END LOOP;
    END IF;
    SELECT coalesce(string_agg(' AND ' || value,''),'') INTO condicion FROM jsonb_each_text(condiciones);
    consulta := cabecera || ', filtrada AS NOT MATERIALIZED (SELECT * FROM base WHERE ' || criterios || condicion || $pagina$),
      pagina AS (SELECT * FROM filtrada ORDER BY CASE WHEN lista~'^[0-9]+$' THEN lista::numeric END NULLS LAST,lista,numero_persona,sku LIMIT $8 OFFSET $9),
      totales AS (SELECT count(*) registros,count(DISTINCT lista) listas,count(DISTINCT kit_id) kits,
        coalesce(sum(cantidad),0) prendas_requeridas,coalesce(sum(validado),0) prendas_validadas FROM filtrada)
      SELECT jsonb_build_object('filas',coalesce((SELECT jsonb_agg(to_jsonb(p) ORDER BY CASE WHEN lista~'^[0-9]+$' THEN lista::numeric END NULLS LAST,lista,numero_persona,sku) FROM pagina p),'[]'),
        'total',t.registros,'metricas',to_jsonb(t),'opciones',$pagina$ ||
      CASE WHEN opciones_sql='' THEN '''{}''::jsonb' ELSE '(SELECT jsonb_object_agg(campo,valores) FROM (' || opciones_sql || ') f)' END || ') FROM totales t';
    EXECUTE consulta INTO respuesta USING p_operacion,fecha_carga,op.cliente,p_buscar,p_desde,p_hasta,p_filtros,p_tamano,(p_pagina-1)*p_tamano;
    RETURN respuesta || jsonb_build_object('pagina',p_pagina,'tamano',p_tamano,'vista',p_vista,'fecha_tipo',campo_fecha);
  END;
 END IF;
 WITH kits AS MATERIALIZED($fragmento$);
 f:=replace(f,chr(13),'');
 IF md5(f)<>'eef62453abfdf114ef90aa161fb89c7e' THEN RAISE EXCEPTION 'Firma candidata incorrecta'; END IF;
 EXECUTE f;
END $parche$;
COMMIT;
SELECT md5(replace(pg_get_functiondef('public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)'::regprocedure),chr(13),'')) AS firma_base;
