-- Traslada únicamente el kit seleccionado a un contenedor existente de su lista.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
DO $instalar$
DECLARE
 f text;
 marca text := ' WHEN ''cambiar_tipo_contenedor'' THEN';
 peticiones text := 'IF p_accion IN(''cambiar_tipo_contenedor'',';
 consulta text := ' SELECT * INTO op FROM public.masiva_operaciones WHERE id=p_operacion;';
 lectura text := $leer$
 IF p_vista='contenedores_lista' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',c.id,'numero',c.numero,
   'nombre',coalesce(c.empaque_snapshot->>'nombre', 'Sin especificar')) ORDER BY c.numero),'[]'::jsonb)
   INTO filas FROM public.masiva_cajas c WHERE c.operacion_id=p_operacion AND c.lista=p_lista;
  RETURN jsonb_build_object('filas',filas);
 END IF;
$leer$;
 accion text := $traslado$ WHEN 'trasladar_kit_contenedor' THEN
  SELECT * INTO k FROM public.masiva_kits
    WHERE id=(p_datos->>'kit_id')::uuid AND operacion_id=operacion FOR UPDATE;
  SELECT * INTO v_caja_origen FROM public.masiva_cajas
    WHERE id=k.caja_id AND operacion_id=operacion AND lista=k.lista FOR UPDATE;
  IF v_caja_origen.id IS NULL OR v_caja_origen.id IS DISTINCT FROM (p_datos->>'caja_id')::uuid THEN
   RAISE EXCEPTION 'El contenedor de origen cambió. Consulta nuevamente el kit.';
  END IF;
  SELECT * INTO caja FROM public.masiva_cajas WHERE operacion_id=operacion AND lista=k.lista
    AND numero=(p_datos->>'caja_destino')::integer FOR UPDATE;
  IF caja.id IS NULL OR caja.id IS DISTINCT FROM (p_datos->>'caja_destino_id')::uuid THEN
   RAISE EXCEPTION 'El destino no está disponible. Contenedores de esta lista: %.',
    (SELECT string_agg(c.numero::text, ', ' ORDER BY c.numero) FROM public.masiva_cajas c
      WHERE c.operacion_id=operacion AND c.lista=k.lista);
  END IF;
  IF caja.id=v_caja_origen.id THEN
   RAISE EXCEPTION 'Selecciona un contenedor diferente al actual.';
  END IF;
  UPDATE public.masiva_kits SET caja_id=caja.id WHERE id=k.id;
  DELETE FROM public.masiva_cajas c WHERE c.id=v_caja_origen.id
    AND NOT EXISTS(SELECT 1 FROM public.masiva_kits otro WHERE otro.caja_id=c.id)
    RETURNING to_jsonb(c) INTO v_empaque_eliminado;
  anterior:=to_jsonb(v_caja_origen);
  evento_kit:=k.id;
  resultado:=jsonb_build_object('id',k.id,'lista',k.lista,'caja_id',caja.id,'caja',caja.numero,
    'empaque_actual',to_jsonb(caja),'empaque_anterior',anterior,'empaque_eliminado',v_empaque_eliminado);
$traslado$;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.masiva_operaciones WHERE id='0549d201-2e53-46c2-a8e4-ed2decb919bd' AND nombre='MASIVA PRUEBA III 2026') THEN
  RAISE EXCEPTION 'No coincide el proyecto esperado';
 END IF;
 f:=replace(pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure),chr(13),'');
 IF position(' WHEN ''trasladar_kit_contenedor'' THEN' IN f)=0 THEN
  IF position('public.masiva_acceso()' IN f)=0
    OR position('SELECT * INTO op FROM public.masiva_operaciones WHERE id=operacion FOR UPDATE' IN f)=0
    OR length(f)-length(replace(f,marca,''))<>length(marca)
    OR length(f)-length(replace(f,peticiones,''))<>length(peticiones) THEN
   RAISE EXCEPTION 'Acción de Masiva inesperada';
  END IF;
  f:=replace(f,peticiones,'IF p_accion IN(''trasladar_kit_contenedor'',''cambiar_tipo_contenedor'',');
  EXECUTE replace(f,marca,replace(accion,chr(13),'')||marca);
 END IF;
 f:=replace(pg_get_functiondef('public.masiva_consultar(uuid,text,text,integer,text)'::regprocedure),chr(13),'');
 IF position('IF p_vista=''contenedores_lista'' THEN' IN f)=0 THEN
  IF position('IF NOT public.masiva_acceso()' IN f) NOT BETWEEN 1 AND position(consulta IN f)
    OR length(f)-length(replace(f,consulta,''))<>length(consulta) THEN
   RAISE EXCEPTION 'Consulta de Masiva inesperada';
  END IF;
  EXECUTE replace(f,consulta,replace(lectura,chr(13),'')||consulta);
 END IF;
END $instalar$;
COMMIT;
SELECT position(' WHEN ''trasladar_kit_contenedor'' THEN' IN pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure))>0
 AND position('IF p_vista=''contenedores_lista'' THEN' IN pg_get_functiondef('public.masiva_consultar(uuid,text,text,integer,text)'::regprocedure))>0 AS instalado;
