-- Lecturas 156: sin modificar datos operativos ni configuracion del servidor.
BEGIN;
SET LOCAL lock_timeout='500ms';
SET LOCAL statement_timeout='25s';
DO $patch$
DECLARE f text;patron text;nuevo text;a pg_proc;b pg_proc;v pg_class;w pg_class;
BEGIN
 IF nullif(current_setting('app.settings.project_ref',true),'') IS NOT NULL
 AND current_setting('app.settings.project_ref',true)<>'igfuafcekcpugpmsoqbe'
 THEN RAISE EXCEPTION 'Proyecto incorrecto para esta migracion'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.masiva_operaciones WHERE id='0549d201-2e53-46c2-a8e4-ed2decb919bd' AND nombre='MASIVA PRUEBA III 2026')
 THEN RAISE EXCEPTION 'Operacion de destino no coincide'; END IF;
 SELECT * INTO a FROM pg_proc WHERE oid='public.masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)'::regprocedure;
 f:=replace(pg_get_functiondef(a.oid),chr(13),'');
 IF md5(f)='ccb4af1301d6391e44479aeb85991ba6' THEN
  f:=replace(f,'), por_fecha AS MATERIALIZED(', '), por_fecha AS NOT MATERIALIZED(');
  f:=replace(f,E'BEGIN\n',E'BEGIN\n -- masiva156_lecturas_agrupadas\n');
  f:=replace(f,chr(13),'');
  IF md5(f)<>'9555af157d46aa323f56afafe294336b' THEN RAISE EXCEPTION 'Definicion candidata inesperada'; END IF;
  EXECUTE f;
 ELSIF md5(f)<>'9555af157d46aa323f56afafe294336b' THEN RAISE EXCEPTION 'Definicion vigente inesperada: masiva_maestro_consultar(uuid,text,text,jsonb,integer,integer,text,date,date,boolean)'; END IF;
 SELECT * INTO b FROM pg_proc WHERE oid=a.oid;
 IF (a.oid,a.proowner,a.proacl,a.provolatile,a.prosecdef,a.proconfig) IS DISTINCT FROM (b.oid,b.proowner,b.proacl,b.provolatile,b.prosecdef,b.proconfig)
 THEN RAISE EXCEPTION 'Metadatos de funcion alterados'; END IF;
 SELECT * INTO a FROM pg_proc WHERE oid='public.masiva_consultar(uuid,text,text,integer,text)'::regprocedure;
 f:=replace(pg_get_functiondef(a.oid),chr(13),'');
 IF md5(f)='2dc0ab466d56c894463734377227181e' THEN
  f:=substring(f FROM 1 FOR position($needle$ SELECT jsonb_build_object('kits'$needle$ IN f)-1)||$metrics$ WITH kits_op AS MATERIALIZED(
 SELECT id,armado,estado,validacion_inicio,validacion_fin FROM public.masiva_kits WHERE operacion_id=p_operacion
 ), k AS(
 SELECT count(*) AS total,count(*) FILTER(WHERE armado IS NOT NULL) AS armados,
  count(*) FILTER(WHERE estado='validado') AS validados,count(*) FILTER(WHERE estado='parcial') AS parciales,
  min(validacion_inicio) AS inicio,max(validacion_fin) AS fin FROM kits_op
 ), i AS(
 SELECT coalesce(sum(validado),0) AS validado,coalesce(sum(esperado),0) AS esperado,
  coalesce(sum(recibido),0) AS recibido,coalesce(sum(recibido-validado),0) AS disponible
 FROM public.masiva_inventario WHERE operacion_id=p_operacion
 ), m AS(
 SELECT min(creado) AS primera,max(creado) AS ultima FROM public.masiva_movimientos
 WHERE operacion_id=p_operacion AND tipo='recepcion'
 ), segundos AS(
 SELECT coalesce(sum(segundos+CASE WHEN estado='en_curso' THEN extract(epoch FROM now()-ultimo_inicio) ELSE 0 END),0) AS total
 FROM public.masiva_asignaciones WHERE operacion_id=p_operacion
 ), promedio AS(
 SELECT coalesce(round(sum(s.segundos)/nullif(sum(coalesce(c.n,0)),0),2),0) AS valor
 FROM public.masiva_asignaciones s
 LEFT JOIN (SELECT x.asignacion_id,count(*) AS n FROM public.masiva_kits x
  JOIN public.masiva_asignaciones destino ON destino.id=x.asignacion_id
  WHERE destino.operacion_id=p_operacion AND destino.estado='finalizado' GROUP BY x.asignacion_id) c ON c.asignacion_id=s.id
 WHERE s.operacion_id=p_operacion AND s.estado='finalizado'
 )
 SELECT jsonb_build_object('kits',k.total,'armados',k.armados,'validados',k.validados,'parciales',k.parciales,
 'importaciones',coalesce((SELECT jsonb_object_agg(x.tipo,jsonb_build_object('id',x.id,'estado',x.estado,'filas',x.total_filas,'archivo',x.archivo))
  FROM public.masiva_importaciones x WHERE x.operacion_id=p_operacion AND x.estado<>'cancelada'),'{}'::jsonb),
 'unidades',(SELECT coalesce(sum(a.cantidad),0) FROM public.masiva_articulos a JOIN kits_op x ON x.id=a.kit_id),
 'unidades_validadas',i.validado,'esperado',i.esperado,'recibido',i.recibido,'disponible',i.disponible,
 'segundos_empaque',segundos.total,'promedio_segundos_kit',promedio.valor,
 'cajas',(SELECT count(*) FROM public.masiva_cajas WHERE operacion_id=p_operacion),
 'primera_recepcion',m.primera,'ultima_recepcion',m.ultima,
 'duracion_recepcion_segundos',coalesce(extract(epoch FROM m.ultima-m.primera),0),
 'inicio_validacion',k.inicio,
 'fin_validacion',CASE WHEN k.total>0 AND k.validados=k.total THEN k.fin ELSE NULL END,
 'duracion_validacion_segundos',coalesce(extract(epoch FROM
  (CASE WHEN k.validados=k.total THEN k.fin ELSE coalesce(op.cerrado,now()) END)-k.inicio),0),
 'duracion_operacion_segundos',extract(epoch FROM coalesce(op.cerrado,now())-op.creado))
 INTO metricas FROM k CROSS JOIN i CROSS JOIN m CROSS JOIN segundos CROSS JOIN promedio;
$metrics$||substring(f FROM position($needle$ IF p_vista='inventario' THEN$needle$ IN f));
  f:=replace(f,E'BEGIN\n',E'BEGIN\n -- masiva156_lecturas_agrupadas\n');
  f:=replace(f,chr(13),'');
  IF md5(f)<>'5b6667abb9fb0c899a5fe80b9eee05f7' THEN RAISE EXCEPTION 'Definicion candidata inesperada'; END IF;
  EXECUTE f;
 ELSIF md5(f)<>'5b6667abb9fb0c899a5fe80b9eee05f7' THEN RAISE EXCEPTION 'Definicion vigente inesperada: masiva_consultar(uuid,text,text,integer,text)'; END IF;
 SELECT * INTO b FROM pg_proc WHERE oid=a.oid;
 IF (a.oid,a.proowner,a.proacl,a.provolatile,a.prosecdef,a.proconfig) IS DISTINCT FROM (b.oid,b.proowner,b.proacl,b.provolatile,b.prosecdef,b.proconfig)
 THEN RAISE EXCEPTION 'Metadatos de funcion alterados'; END IF;
 SELECT * INTO v FROM pg_class WHERE oid='public.vista_kardex'::regclass;
 f:=replace(pg_get_viewdef(v.oid,true),chr(13),'');
 IF md5(f)='5507a00625c3cdbb281ab19583f68853' THEN
 EXECUTE $view$CREATE OR REPLACE VIEW public.vista_kardex AS
 SELECT item_orden_id,
    numero_op,
    cliente,
    oc,
    codigo,
    descripcion,
    talla,
    cantidad_pedida,
    observacion_op,
    fecha_esperada_produccion,
    fecha_esperada_logistica,
    producido,
    recibido,
    despachado,
    fecha_ultima_entrega,
    fecha_ultima_recepcion,
    pendiente_reproceso,
    pendiente_aliados,
    admin_eliminado_en,
    k.fecha_ultimo_despacho AS fecha_ultimo_despacho
   FROM ( SELECT io.id AS item_orden_id,
            op.numero_op,
            op.cliente,
            io.oc,
            io.codigo,
            io.descripcion,
            io.talla,
            io.cantidad_pedida,
            io.observacion AS observacion_op,
            op.fecha_esperada_produccion,
            op.fecha_esperada_logistica,
            COALESCE(sum(
                CASE m.tipo
                    WHEN 'entrega_produccion'::text THEN m.cantidad
                    WHEN 'devolucion_produccion'::text THEN - m.cantidad
                    WHEN 'liberacion_no_conforme'::text THEN m.cantidad
                    WHEN 'envio_aliado'::text THEN - m.cantidad
                    WHEN 'liberacion_aliado'::text THEN m.cantidad
                    WHEN 'ajuste_faltante_entrega'::text THEN - m.cantidad
                    ELSE 0
                END), 0::bigint) AS producido,
            COALESCE(sum(
                CASE m.tipo
                    WHEN 'recepcion'::text THEN m.cantidad
                    WHEN 'devolucion_produccion'::text THEN - m.cantidad
                    ELSE 0
                END), 0::bigint) AS recibido,
            COALESCE(sum(
                CASE
                    WHEN m.tipo = 'despacho'::text THEN m.cantidad
                    ELSE 0
                END), 0::bigint) AS despachado,
                CASE
                    WHEN io.admin_fecha_entrega_activa THEN (io.admin_fecha_entrega::timestamp without time zone AT TIME ZONE 'America/Bogota'::text)
                    ELSE max(
                    CASE
                        WHEN m.tipo = 'entrega_produccion'::text AND m.admin_correccion_id IS NULL THEN m.fecha
                        ELSE NULL::timestamp with time zone
                    END)
                END AS fecha_ultima_entrega,
            max(
                CASE
                    WHEN m.tipo = 'recepcion'::text AND m.admin_correccion_id IS NULL THEN m.fecha
                    ELSE NULL::timestamp with time zone
                END) AS fecha_ultima_recepcion,
            COALESCE(sum(
                CASE m.tipo
                    WHEN 'devolucion_produccion'::text THEN m.cantidad
                    WHEN 'liberacion_no_conforme'::text THEN - m.cantidad
                    ELSE 0
                END), 0::bigint) AS pendiente_reproceso,
            COALESCE(sum(
                CASE m.tipo
                    WHEN 'envio_aliado'::text THEN m.cantidad
                    WHEN 'liberacion_aliado'::text THEN - m.cantidad
                    ELSE 0
                END), 0::bigint) AS pendiente_aliados,
            max(m.fecha) FILTER(WHERE m.tipo='despacho' AND m.cantidad>0) AS fecha_ultimo_despacho,
            io.admin_eliminado_en
           FROM items_orden io
             JOIN ordenes_produccion op ON op.id = io.orden_id
             LEFT JOIN movimientos m ON m.item_orden_id = io.id
          GROUP BY io.id, op.numero_op, op.cliente, op.fecha_esperada_produccion, op.fecha_esperada_logistica) k;$view$;
 ELSIF md5(f)<>'08c871006959aee38fd093b338c502c8' THEN RAISE EXCEPTION 'Vista Kardex vigente inesperada'; END IF;
 IF md5(replace(pg_get_viewdef(v.oid,true),chr(13),''))<>'08c871006959aee38fd093b338c502c8' THEN RAISE EXCEPTION 'Vista Kardex candidata inesperada'; END IF;
 SELECT * INTO w FROM pg_class WHERE oid=v.oid;
 IF (v.oid,v.relowner,v.relacl,v.reloptions) IS DISTINCT FROM (w.oid,w.relowner,w.relacl,w.reloptions) THEN RAISE EXCEPTION 'Metadatos de vista alterados'; END IF;
END $patch$;
CREATE OR REPLACE FUNCTION public.wms_snapshot_lectura()
RETURNS json LANGUAGE plpgsql STABLE SECURITY INVOKER
SET search_path=pg_catalog,public SET statement_timeout='30s' AS $function$
DECLARE resultado json;
BEGIN
 IF NOT public.wms_cuenta_activa() THEN
  RAISE EXCEPTION 'Se requiere una cuenta activa.' USING ERRCODE='42501';
 END IF;
 -- Una lectura por vista, sin repetir uniones/agrupaciones por cada pagina REST.
 -- SECURITY INVOKER conserva los permisos y RLS de las consultas anteriores.
 SELECT json_build_object(
  'version',1,
  'kardex',coalesce((SELECT json_agg(k ORDER BY numero_op DESC NULLS LAST,codigo DESC NULLS LAST) FROM public.vista_kardex k),'[]'::json),
  'stock',coalesce((SELECT json_agg(s) FROM public.vista_stock_ubicacion_detalle s),'[]'::json),
  'lote_items',coalesce((SELECT json_agg(l ORDER BY fecha_envio DESC NULLS LAST) FROM public.vista_lote_items_detalle l),'[]'::json),
  'reservas',coalesce((SELECT json_agg(json_build_object('item_id',r.item_id,'cantidad',r.cantidad,
   'ubicacion',CASE WHEN u.id IS NULL THEN NULL ELSE json_build_object('codigo',u.codigo) END)
   ORDER BY r.despacho_id DESC NULLS LAST,r.item_id DESC NULLS LAST,r.ubicacion_id DESC NULLS LAST)
   FROM public.reservas_despacho r LEFT JOIN public.ubicaciones u ON u.id=r.ubicacion_id),'[]'::json))
 INTO resultado;
 RETURN resultado;
END $function$;

REVOKE ALL ON FUNCTION public.wms_snapshot_lectura() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.wms_snapshot_lectura() TO authenticated,service_role;
NOTIFY pgrst,'reload schema';
COMMIT;
SELECT 'lecturas156' AS version,md5(replace(pg_get_viewdef('public.vista_kardex'::regclass,true),chr(13),'')) AS kardex_md5,
 NOT p.prosecdef AND p.provolatile='s' AS invocador_estable,
 has_function_privilege('authenticated',p.oid,'execute') AND NOT has_function_privilege('anon',p.oid,'execute') AS acceso_conservado
 FROM pg_proc p WHERE p.oid='public.wms_snapshot_lectura()'::regprocedure;
