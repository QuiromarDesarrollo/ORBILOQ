-- Emisiones incrementales de listas de empaque. Requiere la migración de PDF parcial.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='30s';
DO $migration$
DECLARE
 f text := replace(pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure),chr(13),'');
 marca text := 'masiva165_kits_nuevos';
 regla text := $src$NOT IN ('completos','pendientes')$src$;
 seleccion text := $src$WHEN 'completos' THEN c.id IS NOT NULL$src$;
 modo text := $src$CASE p_datos->>'vista_pdf'$src$;
 punto text := $src$IF p_datos ? 'vista_pdf' THEN -- masiva164_vista_pdf$src$;
 bloque text;
BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.masiva_operaciones WHERE id='0549d201-2e53-46c2-a8e4-ed2decb919bd' AND nombre='MASIVA PRUEBA III 2026') THEN
  RAISE EXCEPTION 'Proyecto incorrecto';
 END IF;
 IF position(marca IN f)>0 THEN RETURN; END IF;
 IF position(regla IN f)=0 OR position(seleccion IN f)=0 OR position(modo IN f)=0 OR position(punto IN f)=0 THEN
  RAISE EXCEPTION 'La definición de emisión no corresponde a la versión esperada';
 END IF;
 f:=replace(f,regla,$src$NOT IN ('completos','pendientes','nuevos')$src$);
 -- Serializa las emisiones de la misma lista antes de leer versiones e historial.
 bloque:=$src$WHEN 'documento' THEN
  PERFORM 1 FROM public.masiva_listas l WHERE l.operacion_id=operacion AND l.lista=p_datos->>'lista' FOR UPDATE;
  IF p_datos->>'vista_pdf'='nuevos' AND p_datos->>'tipo' IS DISTINCT FROM 'lista' THEN
   RAISE EXCEPTION 'Los kits nuevos se emiten en una lista de empaque.';
  END IF;$src$;
 IF position($src$WHEN 'documento' THEN$src$ IN f)=0 THEN RAISE EXCEPTION 'Falta la acción documento'; END IF;
 f:=replace(f,$src$WHEN 'documento' THEN$src$,bloque);
 f:=replace(f,modo,$src$CASE (CASE WHEN p_datos->>'vista_pdf'='nuevos' THEN 'completos' ELSE p_datos->>'vista_pdf' END)$src$);
 bloque:=$src$IF p_datos->>'vista_pdf'='nuevos' THEN -- masiva165_kits_nuevos
   IF jsonb_array_length(snapshot->'kits')=0 THEN RAISE EXCEPTION 'Sin kits completos para descargar.'; END IF;
   WITH emitidos AS MATERIALIZED (
    SELECT DISTINCT kit->>'id' AS id
    FROM public.masiva_documentos d
    CROSS JOIN LATERAL jsonb_array_elements(d.snapshot->'kits') kit
    WHERE d.operacion_id=operacion AND d.lista=p_datos->>'lista' AND d.tipo='lista'
      AND (d.snapshot->>'vista_pdf' IN ('completos','nuevos')
        OR (d.snapshot->>'vista_pdf' IS NULL AND nullif(kit->>'caja','') IS NOT NULL
          AND (SELECT bool_and(coalesce((a->>'cantidad')::int>0 AND (a->>'validado')::int=(a->>'cantidad')::int,false))
               FROM jsonb_array_elements(kit->'articulos') a)))
   )
   SELECT jsonb_set(snapshot,'{kits}',coalesce(jsonb_agg(c.kit ORDER BY c.ord),'[]'::jsonb))
   INTO snapshot FROM jsonb_array_elements(snapshot->'kits') WITH ORDINALITY AS c(kit,ord)
   WHERE NOT EXISTS(SELECT 1 FROM emitidos e WHERE e.id=c.kit->>'id');
   IF jsonb_array_length(snapshot->'kits')=0 THEN RAISE EXCEPTION 'Todos los kits completos ya tienen lista de empaque.'; END IF;
  END IF;
  $src$;
 f:=replace(f,punto,bloque||punto);
 EXECUTE f;
END $migration$;
COMMIT;
SELECT position('masiva165_kits_nuevos' IN pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure))>0 AS aplicado;
