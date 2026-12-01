-- SOLO ORBILOQ-DEV. Fixture aislado, sin movimientos permanentes.
BEGIN;
SET LOCAL statement_timeout='30s';
DO $test$
DECLARE
  actor uuid;
  op uuid := gen_random_uuid();
  pa uuid := gen_random_uuid();
  fr uuid := gen_random_uuid();
  inicio jsonb;
  peticion jsonb;
  lectura jsonb;
  obsoleta jsonb;
  r jsonb;
  antes jsonb;
  despues jsonb;
  err text;
BEGIN
  SELECT auth_id INTO STRICT actor FROM public.usuarios WHERE activo AND auth_id IS NOT NULL
    AND coalesce(roles,ARRAY[rol]) @> ARRAY['admin'] LIMIT 1;
  PERFORM set_config('request.jwt.claim.sub',actor::text,true);
  INSERT INTO public.masiva_operaciones(id,nombre,cliente,creado_por) VALUES(op,'Prueba 163','Ficticio',actor);
  INSERT INTO public.masiva_personal(id,nombre,creado_por) VALUES(pa,'Prueba A163',actor),(fr,'Prueba B163',actor);
  INSERT INTO public.masiva_listas(operacion_id,lista) VALUES(op,'608');
  INSERT INTO public.masiva_kits(operacion_id,lista,numero_persona,cedula,nombre)
    SELECT op,'608',g,'FICTICIO'||g,'Persona'||g FROM generate_series(1,90)g;
  inicio := jsonb_build_object('operacion_id',op,'lista','608','accion','iniciar','alcance','rango');
  PERFORM public.masiva_ejecutar('registrar_empaque',inicio||jsonb_build_object('empacador_id',pa,'desde',1,'hasta',50,'request_id',gen_random_uuid()));
  PERFORM public.masiva_ejecutar('registrar_empaque',inicio||jsonb_build_object('empacador_id',fr,'desde',51,'hasta',90,'request_id',gen_random_uuid()));
  peticion := jsonb_build_object('operacion_id',op,'lista','608','alcance','todos','accion','registrar');
  obsoleta := public.masiva_empaque_consultar(op,'608')->'kits';
  r := public.masiva_ejecutar('registrar_empaque',peticion||jsonb_build_object('empacador_id',fr,'kits_esperados',obsoleta,'request_id',gen_random_uuid()));
  IF (r->>'kits')::int<>40 OR (r->>'pendientes_lista')::int<>50 THEN RAISE EXCEPTION 'Primer cierre incorrecto: %',r->>'kits'; END IF;
  SELECT jsonb_agg(to_jsonb(k) ORDER BY id) INTO antes FROM public.masiva_kits k WHERE operacion_id=op AND numero_persona>=51;
  BEGIN
    PERFORM public.masiva_ejecutar('registrar_empaque',peticion||jsonb_build_object('empacador_id',pa,'kits_esperados',obsoleta,'request_id',gen_random_uuid()));
  EXCEPTION WHEN OTHERS THEN err:=SQLERRM;
  END;
  IF err IS NULL OR err NOT LIKE '%otra estación%' THEN RAISE EXCEPTION 'No se rechazó la consulta obsoleta'; END IF;
  lectura := public.masiva_empaque_consultar(op,'608');
  peticion := peticion||jsonb_build_object('empacador_id',pa,'kits_esperados',lectura->'kits','request_id',gen_random_uuid(),'confirmar_responsable',true);
  r := public.masiva_ejecutar('registrar_empaque',peticion);
  IF NOT (r @> '{"kits":50,"nuevos":50,"reasignados":0,"pendientes_lista":0,"total_lista":90}') THEN RAISE EXCEPTION 'Resultado de cierre incorrecto'; END IF;
  SELECT jsonb_agg(to_jsonb(k) ORDER BY id) INTO despues FROM public.masiva_kits k WHERE operacion_id=op AND numero_persona>=51;
  IF antes IS DISTINCT FROM despues THEN RAISE EXCEPTION 'Se modificaron kits ya terminados'; END IF;
  IF (SELECT count(*) FROM public.masiva_kits WHERE operacion_id=op AND armado IS NOT NULL
      AND empacador_id=CASE WHEN numero_persona<=50 THEN pa ELSE fr END)<>90 THEN RAISE EXCEPTION 'Distribución incorrecta'; END IF;
  IF (SELECT count(*) FROM public.masiva_asignaciones WHERE operacion_id=op AND estado='finalizado'
      AND ((empacador_id=pa AND desde=1 AND hasta=50) OR (empacador_id=fr AND desde=51 AND hasta=90)))<>2 THEN RAISE EXCEPTION 'Jornadas incorrectas'; END IF;
  IF public.masiva_ejecutar('registrar_empaque',peticion) IS DISTINCT FROM r THEN RAISE EXCEPTION 'Reintento no idempotente'; END IF;
  err:=NULL;
  BEGIN
    PERFORM public.masiva_ejecutar('registrar_empaque',peticion||jsonb_build_object('kits_esperados',public.masiva_empaque_consultar(op,'608')->'kits','request_id',gen_random_uuid()));
  EXCEPTION WHEN OTHERS THEN err:=SQLERRM;
  END;
  IF err IS NULL OR err NOT LIKE '%No hay kits disponibles%' THEN RAISE EXCEPTION 'Se permitió cerrar una lista ya terminada'; END IF;
END $test$;
ROLLBACK;
SELECT 'DEV OK: 50 y 40 terminados, 0 reasignados, reintento y concurrencia verificados, fixture revertido' AS verificacion;
