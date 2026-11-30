-- Solo lectura: comprobacion con listas reales y rol autenticado, sin fixtures.
BEGIN READ ONLY;
SET LOCAL statement_timeout='60s';
DO $test$
DECLARE actor uuid; op uuid:='3dfe3397-261f-4446-b148-657adcabb076';
 r jsonb; esperado bigint; v_ciudad text; combinados bigint;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.masiva_operaciones WHERE id=op AND nombre='Masiva III 2026')
 THEN RAISE EXCEPTION 'No coincide produccion'; END IF;
 SELECT auth_id INTO STRICT actor FROM public.usuarios WHERE activo AND auth_id IS NOT NULL
 AND 'admin'=ANY(coalesce(roles,ARRAY[rol])) ORDER BY auth_id LIMIT 1;
 SELECT count(*) INTO esperado FROM public.masiva_listas WHERE operacion_id=op;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado');
 IF (r->>'total')::bigint<>esperado OR NOT r->'opciones'->'sector' ? 'TRANSPORTADORA'
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(r->'filas') f WHERE NOT f ? 'sector')
 THEN RAISE EXCEPTION 'Columna, total o faceta de Sector incorrectos'; END IF;
 EXECUTE 'RESET ROLE';
 SELECT count(*),min(l.ciudad) INTO esperado,v_ciudad FROM public.masiva_listas l
 WHERE operacion_id=op AND sector='TRANSPORTADORA';
 SELECT count(*) INTO combinados FROM public.masiva_listas l
 WHERE operacion_id=op AND sector='TRANSPORTADORA' AND l.ciudad=v_ciudad;
 EXECUTE 'SET LOCAL ROLE authenticated';
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',p_filtros=>' {"sector":["TRANSPORTADORA"]}');
 IF (r->>'total')::bigint<>esperado OR EXISTS(SELECT 1 FROM jsonb_array_elements(r->'filas') f
 WHERE f->>'sector' IS DISTINCT FROM 'TRANSPORTADORA')
 THEN RAISE EXCEPTION 'Filtro Sector incorrecto'; END IF;
 r:=public.masiva_maestro_consultar(p_operacion=>op,p_vista=>'listado',
 p_filtros=>jsonb_build_object('sector',jsonb_build_array('TRANSPORTADORA'),'ciudad',jsonb_build_array(v_ciudad)));
 IF (r->>'total')::bigint<>combinados THEN RAISE EXCEPTION 'Filtro combinado incorrecto'; END IF;
 EXECUTE 'RESET ROLE';
 RAISE NOTICE 'Sector: % listas TRANSPORTADORA; % en ciudad seleccionada',esperado,combinados;
END $test$;
ROLLBACK;
SELECT 'OK 021 PRODUCCION: Sector, facetas globales y filtros combinados coinciden con las listas reales; solo lectura' AS resultado;

