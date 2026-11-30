-- Solo lectura. Tres listas existentes; no crea fixtures ni altera cantidades.
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout='60s';
DO $check$
DECLARE op uuid:='0549d201-2e53-46c2-a8e4-ed2decb919bd'; actor uuid; r jsonb; fila jsonb; esperado bigint; selected_count text;
BEGIN
 SELECT auth_id INTO STRICT actor FROM public.usuarios WHERE activo AND auth_id IS NOT NULL AND 'admin'=ANY(coalesce(roles,ARRAY[rol])) ORDER BY auth_id LIMIT 1;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>' {"lista":["632","516","857"]}');
 EXECUTE 'RESET ROLE';
 IF (r->>'total')::int<>3 THEN RAISE EXCEPTION 'Faltan listas de comprobacion'; END IF;
 FOR fila IN SELECT value FROM jsonb_array_elements(r->'filas') LOOP
  SELECT count(*) INTO esperado FROM public.masiva_kits k WHERE k.operacion_id=op AND k.lista=fila->>'lista' AND (k.armado IS NOT NULL OR k.caja_id IS NOT NULL);
  IF (fila->>'kits_empacados')::bigint IS DISTINCT FROM esperado THEN RAISE EXCEPTION 'Contador incorrecto en lista %',fila->>'lista'; END IF;
 END LOOP;
 selected_count:=r->'filas'->0->>'kits_empacados';
 PERFORM set_config('orbiloq.counter155',jsonb_build_object('casos',(SELECT jsonb_agg(jsonb_build_object('lista',f->>'lista','totales',f->'kits_totales','empacados',f->'kits_empacados','validados',f->'kits_validados','estado',f->>'estado')) FROM jsonb_array_elements(r->'filas') f))::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>jsonb_build_object('lista',jsonb_build_array('632','516','857'),'kits_empacados',jsonb_build_array(selected_count)));
 IF (r->>'total')::int<1 OR EXISTS(SELECT 1 FROM jsonb_array_elements(r->'filas') f WHERE f->>'kits_empacados' IS DISTINCT FROM selected_count)
 THEN RAISE EXCEPTION 'Filtro del contador incorrecto'; END IF;
 EXECUTE 'RESET ROLE';
END $check$;
SELECT current_setting('orbiloq.counter155')::jsonb||jsonb_build_object('resultado','OK: contador y filtro coinciden con registros reales; solo lectura') revision;
ROLLBACK;
