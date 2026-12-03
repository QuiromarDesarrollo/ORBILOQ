-- ORBILOQ producción. Versiona la selección y conserva el formato de las versiones históricas.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='30s';

DO $migration$
DECLARE
 f text := replace(pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure),chr(13),'');
 previo text;
 nuevo text;
BEGIN
 IF NOT EXISTS (SELECT 1 FROM public.masiva_operaciones WHERE id='3dfe3397-261f-4446-b148-657adcabb076' AND nombre='Masiva III 2026') THEN
  RAISE EXCEPTION 'Este archivo requiere ORBILOQ producción';
 END IF;
 IF position('masiva164_vista_pdf' IN f)>0 THEN RETURN; END IF;

 previo := $sql$  IF EXISTS(SELECT 1 FROM public.masiva_kits kit_fila WHERE kit_fila.operacion_id=operacion AND kit_fila.lista=p_datos->>'lista'
   AND kit_fila.caja_id IS NULL AND EXISTS(SELECT 1 FROM public.masiva_articulos a WHERE a.kit_id=kit_fila.id AND a.validado>0))$sql$;
 nuevo := $sql$  IF p_datos ? 'vista_pdf' AND coalesce(p_datos->>'vista_pdf','') NOT IN ('completos','pendientes') THEN
   RAISE EXCEPTION 'Selecciona un contenido válido para el PDF';
  END IF;
  IF NOT (p_datos ? 'vista_pdf') AND EXISTS(SELECT 1 FROM public.masiva_kits kit_fila WHERE kit_fila.operacion_id=operacion AND kit_fila.lista=p_datos->>'lista'
   AND kit_fila.caja_id IS NULL AND EXISTS(SELECT 1 FROM public.masiva_articulos a WHERE a.kit_id=kit_fila.id AND a.validado>0))$sql$;
 previo:=replace(previo,chr(13),'');
 IF position(previo IN f)=0 THEN RAISE EXCEPTION 'Guarda de empaque inesperada'; END IF;
 f:=replace(f,previo,nuevo);

 previo := $sql$  IF NOT EXISTS(SELECT 1 FROM public.masiva_kits kit_fila WHERE kit_fila.operacion_id=operacion AND kit_fila.lista=p_datos->>'lista' AND kit_fila.caja_id IS NOT NULL$sql$;
 previo:=replace(previo,chr(13),'');
 IF position(previo IN f)=0 THEN RAISE EXCEPTION 'Guarda de emisión inesperada'; END IF;
 f:=replace(f,previo,replace(previo,'IF NOT EXISTS','IF NOT (p_datos ? ''vista_pdf'') AND NOT EXISTS'));

 previo := $sql$WHERE kit_fila.operacion_id=operacion AND kit_fila.lista=l.lista AND kit_fila.caja_id IS NOT NULL
    AND EXISTS(SELECT 1 FROM public.masiva_articulos a WHERE a.kit_id=kit_fila.id AND a.validado>0)$sql$;
 nuevo := $sql$WHERE kit_fila.operacion_id=operacion AND kit_fila.lista=l.lista AND
    CASE p_datos->>'vista_pdf'
    WHEN 'pendientes' THEN EXISTS(SELECT 1 FROM public.masiva_articulos a WHERE a.kit_id=kit_fila.id AND a.validado<a.cantidad)
    WHEN 'completos' THEN c.id IS NOT NULL AND c.operacion_id=operacion AND c.lista=l.lista
     AND (SELECT bool_and(a.validado=a.cantidad) FROM public.masiva_articulos a WHERE a.kit_id=kit_fila.id)
    ELSE kit_fila.caja_id IS NOT NULL AND EXISTS(SELECT 1 FROM public.masiva_articulos a WHERE a.kit_id=kit_fila.id AND a.validado>0)
    END$sql$;
 previo:=replace(previo,chr(13),'');
 IF position(previo IN f)=0 THEN RAISE EXCEPTION 'Selección de kits inesperada'; END IF;
 f:=replace(f,previo,nuevo);

 previo := $sql$  INSERT INTO public.masiva_documentos(operacion_id,lista,tipo,version,snapshot,creado_por)$sql$;
 nuevo := $sql$  IF p_datos ? 'vista_pdf' THEN -- masiva164_vista_pdf
   IF jsonb_array_length(snapshot->'kits')=0 THEN
    IF p_datos->>'vista_pdf'='pendientes' THEN RAISE EXCEPTION 'Sin prendas pendientes para descargar.'; END IF;
    RAISE EXCEPTION 'Sin kits completos para descargar.';
   END IF;
   snapshot:=snapshot || jsonb_build_object('vista_pdf',p_datos->>'vista_pdf');
  END IF;
$sql$;
 previo:=replace(previo,chr(13),'');
 IF position(previo IN f)=0 THEN RAISE EXCEPTION 'Registro de versión inesperado'; END IF;
 f:=replace(f,previo,nuevo || previo);

 previo := $sql$IF p_datos->>'tipo'='lista' THEN
   UPDATE public.masiva_listas SET fecha_generado=ahora$sql$;
 previo:=replace(previo,chr(13),'');
 IF position(previo IN f)=0 THEN RAISE EXCEPTION 'Fecha de emisión inesperada'; END IF;
 f:=replace(f,previo,replace(previo,' THEN',' AND (snapshot->>''vista_pdf'') IS DISTINCT FROM ''pendientes'' THEN'));

 previo := $sql$AND d.lista=p_datos->>'lista' AND d.tipo='lista') THEN$sql$;
 previo:=replace(previo,chr(13),'');
 IF position(previo IN f)=0 THEN RAISE EXCEPTION 'Reimpresión inesperada'; END IF;
 f:=replace(f,previo,replace(previo,') THEN',' AND (d.snapshot->>''vista_pdf'') IS DISTINCT FROM ''pendientes'') THEN'));
 EXECUTE f;
END $migration$;
COMMIT;
SELECT position('masiva164_vista_pdf' IN pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure))>0 AS aplicado;
