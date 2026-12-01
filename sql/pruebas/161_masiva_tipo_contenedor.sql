-- Cambia el tipo en el contenedor de la lista. Los kits conservan su registro.
BEGIN;
SET LOCAL lock_timeout='1s';
SET LOCAL statement_timeout='30s';
DO $patch$
DECLARE
 f text;
 marca text := ' WHEN ''guardar_personal'' THEN';
 peticiones text := 'IF p_accion IN(''recibir'',''validar'',';
 rama text := $rama$ WHEN 'cambiar_tipo_contenedor' THEN
  -- El bloqueo de la operacion y la comprobacion de estado preceden al CASE.
  SELECT * INTO k FROM public.masiva_kits
   WHERE operacion_id=operacion AND id=(p_datos->>'kit_id')::uuid FOR UPDATE;
  SELECT * INTO caja FROM public.masiva_cajas
   WHERE id=k.caja_id AND operacion_id=operacion AND lista=k.lista FOR UPDATE;
  IF caja.id IS NULL OR caja.id IS DISTINCT FROM (p_datos->>'caja_id')::uuid
   OR caja.numero IS DISTINCT FROM (p_datos->>'caja')::integer
   OR coalesce(caja.empaque_catalogo_id,caja.empaque_id) IS DISTINCT FROM (p_datos->>'empaque_anterior_id')::uuid THEN
   RAISE EXCEPTION 'El contenedor cambió. Consulta nuevamente el kit antes de corregir el tipo de empaque.';
  END IF;
  v_empaque_solicitado:=(p_datos->>'empaque_id')::uuid;
  IF v_empaque_solicitado=coalesce(caja.empaque_catalogo_id,caja.empaque_id) THEN
   RAISE EXCEPTION 'Selecciona un tipo de empaque diferente al actual.';
  END IF;
  SELECT to_jsonb(e) INTO v_catalogo_empaque FROM public.masiva_catalogo_empaques e
   WHERE e.id=v_empaque_solicitado AND e.activo FOR SHARE;
  IF v_catalogo_empaque IS NULL OR v_catalogo_empaque->>'peso_lleno' IS NULL THEN
   RAISE EXCEPTION 'Selecciona un empaque activo con peso promedio configurado.';
  END IF;
  anterior:=to_jsonb(caja);
  UPDATE public.masiva_cajas SET empaque_id=NULL,empaque_catalogo_id=v_empaque_solicitado,
   empaque_snapshot=v_catalogo_empaque WHERE id=caja.id RETURNING * INTO caja;
  evento_kit:=k.id;
  resultado:=jsonb_build_object('id',k.id,'caja_id',caja.id,'caja',caja.numero,'lista',caja.lista,
   'empaque_anterior',anterior,'empaque_actual',to_jsonb(caja),
   'kits_afectados',(SELECT count(*) FROM public.masiva_kits WHERE caja_id=caja.id));
$rama$;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.masiva_operaciones WHERE id='0549d201-2e53-46c2-a8e4-ed2decb919bd' AND nombre='MASIVA PRUEBA III 2026') THEN
  RAISE EXCEPTION 'No coincide el proyecto esperado';
 END IF;
 f:=replace(pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure),chr(13),'');
 IF position(' WHEN ''cambiar_tipo_contenedor'' THEN' IN f)>0 THEN RETURN; END IF;
 IF position('masiva153_tipo_destino' IN f)=0 OR position('public.masiva_acceso()' IN f)=0
  OR position('SELECT * INTO op FROM public.masiva_operaciones WHERE id=operacion FOR UPDATE' IN f)=0
  OR (length(f)-length(replace(f,marca,'')))<>length(marca)
  OR (length(f)-length(replace(f,peticiones,'')))<>length(peticiones) THEN
  RAISE EXCEPTION 'Definición de Masiva inesperada';
 END IF;
 f:=replace(f,peticiones,'IF p_accion IN(''cambiar_tipo_contenedor'',''recibir'',''validar'',');
 EXECUTE replace(f,marca,replace(rama,chr(13),'')||marca);
END $patch$;
COMMIT;
SELECT position(' WHEN ''cambiar_tipo_contenedor'' THEN' IN pg_get_functiondef('public.masiva_ejecutar(text,jsonb)'::regprocedure))>0 AS instalado;
