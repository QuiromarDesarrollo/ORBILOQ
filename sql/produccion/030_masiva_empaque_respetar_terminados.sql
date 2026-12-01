-- Registrar Toda la lista toma solo kits pendientes del empacador o sin asignar.
BEGIN;
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '15s';

CREATE OR REPLACE FUNCTION public.masiva_empaque_lista_completa_interno(d jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
DECLARE
  op uuid := (d->>'operacion_id')::uuid;
  lista_ text := trim(d->>'lista');
  persona uuid := (d->>'empacador_id')::uuid;
  actual jsonb;
  esperado jsonb;
  resultado jsonb;
BEGIN
  IF NOT public.masiva_acceso() THEN
    RAISE EXCEPTION 'Acceso exclusivo de Masiva' USING ERRCODE='42501';
  END IF;
  IF d->>'accion' IS DISTINCT FROM 'registrar' OR d->>'alcance' IS DISTINCT FROM 'todos'
     OR d ? 'desde' OR d ? 'hasta' THEN
    RAISE EXCEPTION 'El registro de toda la lista no admite rango';
  END IF;
  IF jsonb_typeof(d->'kits_esperados') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Consulta la lista antes de registrar sus pendientes';
  END IF;

  -- La entrada pública serializa por operación y conserva la auditoría y el request_id.
  PERFORM 1 FROM public.masiva_kits
    WHERE operacion_id=op AND lista=lista_ ORDER BY id FOR UPDATE;
  SELECT jsonb_agg(jsonb_build_object('id',id,'empacador_id',empacador_id,
           'asignacion_id',asignacion_id,'armado',armado) ORDER BY id)
    INTO actual FROM public.masiva_kits WHERE operacion_id=op AND lista=lista_;
  IF actual IS NULL THEN RAISE EXCEPTION 'Lista sin kits'; END IF;
  SELECT jsonb_agg(jsonb_build_object('id',(f->>'id')::uuid,
           'empacador_id',(f->>'empacador_id')::uuid,'asignacion_id',(f->>'asignacion_id')::uuid,
           'armado',(f->>'armado')::timestamptz) ORDER BY (f->>'id')::uuid)
    INTO esperado FROM jsonb_array_elements(d->'kits_esperados') f;
  IF actual IS DISTINCT FROM esperado THEN
    RAISE EXCEPTION 'La lista cambió en otra estación. Consulta nuevamente antes de registrar';
  END IF;
  IF EXISTS (SELECT 1 FROM public.masiva_kits k
      JOIN public.masiva_asignaciones a ON a.id=k.asignacion_id
      WHERE k.operacion_id=op AND k.lista=lista_ AND k.armado IS NULL
        AND (k.empacador_id IS NULL OR k.empacador_id=persona)
        AND (a.operacion_id<>op OR a.lista<>lista_ OR a.empacador_id<>persona)) THEN
    RAISE EXCEPTION 'La asignación de un kit pendiente requiere revisión';
  END IF;

  -- El alcance pendientes registra solo kits elegibles y cierra sus jornadas reales.
  resultado := public.masiva_empaque_registrar_interno(d || jsonb_build_object('alcance','pendientes'));
  RETURN resultado || jsonb_build_object('nuevos',resultado->'kits','reasignados',0);
END $$;
REVOKE ALL ON FUNCTION public.masiva_empaque_lista_completa_interno(jsonb) FROM PUBLIC, anon, authenticated;
COMMIT;
