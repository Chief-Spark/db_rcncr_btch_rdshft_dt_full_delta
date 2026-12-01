-- ============================================================
-- Diagnostico del fallo de PDN del 2026-12-01 08:34:46
--   Query ID 2847210 | "Query aborted due to read failure on a perm block"
--   codigo 1103 | nodo 1 | fdisk_api.cpp:687
--   Murio en sp_unificacion_r1_preparar_insumo, creando stg_regla1_insumo
--   (sp_unificacion_r1_preparar_insumo.sql:37,51), leyendo por cadena de
--   vistas ds_dba_rncr_batch.edf_views.xpm_bestaccounts.
--
-- COMO SE LANZA
--   * En el cluster de PDN, base dba_rncr_batch (NO en 'dba', que es donde
--     abre DBeaver por defecto).
--   * Un usuario que no sea superusuario SOLO VE SUS PROPIAS CONSULTAS: si
--     sale vacio con el usuario equivocado, eso no prueba que no exista.
--   * Las STL_*/SVL_* se purgan en pocos dias. Sacar esto ANTES de relanzar.
--   * Si todo sale vacio, el equivalente moderno es SYS_QUERY_HISTORY (B8).
-- ============================================================

-- ------------------------------------------------------------
-- B1. LA CONSULTA: cuanto duro de verdad y si aborto.
--     Responde: las 19 h fueron de ESTA consulta o de la cadena entera?
--     STL_QUERY no tiene columna 'elapsed': la duracion se calcula.
-- ------------------------------------------------------------
SELECT query,
       pid,
       xid,
       userid,
       database,
       starttime,
       endtime,
       DATEDIFF(second, starttime, endtime) AS segundos,
       aborted,
       TRIM(querytxt) AS texto
  FROM stl_query
 WHERE query = 2847210;

-- ------------------------------------------------------------
-- B2. EL ERROR INTERNO del motor (mas detallado que el del cliente).
--     Es lo que pide AWS Support.
-- ------------------------------------------------------------
-- CORREGIDO 2026-12-01: stl_error.process NO es el pid, es un NOMBRE de la
-- forma 'query1_127_<query_id>'. Comparar contra stl_query.pid devuelve 0 filas.
SELECT userid, process, recordtime, pid, errcode, file, linenum,
       TRIM(context) AS contexto,
       TRIM(error)   AS error
  FROM stl_error
 WHERE process LIKE '%\_' || 2847210::VARCHAR
 ORDER BY recordtime;

-- Variante por si el pid no casa (sesion distinta): por ventana de tiempo.
SELECT userid, process, recordtime, errcode, file, linenum,
       TRIM(error) AS error
  FROM stl_error
 WHERE recordtime BETWEEN '2026-12-01 08:00:00' AND '2026-12-01 09:00:00'
 ORDER BY recordtime;

-- ------------------------------------------------------------
-- B3. LOS AVISOS DEL PLANIFICADOR. ES LA CONSULTA MAS UTIL DE TODAS.
--     Aqui sale literalmente "Missing query planner statistics",
--     "Nested Loop Join in the query plan" o "Distributed a large number
--     of rows across the network". Si aparece el primero, la hipotesis de
--     las estadisticas del datashare deja de ser hipotesis.
-- ------------------------------------------------------------
SELECT query, slice, segment, step, event_time,
       TRIM(event)    AS evento,
       TRIM(solution) AS solucion
  FROM stl_alert_event_log
 WHERE query = 2847210
 ORDER BY event_time;

-- ------------------------------------------------------------
-- B4. DESGLOSE PASO A PASO: donde se fueron las horas.
--     is_diskbased = 't' -> el paso se derramo a disco (falta memoria).
--     Un solo paso que se lleve casi todo el tiempo es el culpable.
-- ------------------------------------------------------------
-- CORREGIDO 2026-12-01: 'label' tiene que ir en el GROUP BY.
SELECT segment, step,
       TRIM(label) AS etiqueta,
       MAX(elapsed_time)/1000000 AS seg_max,
       SUM(rows)  AS filas,
       SUM(bytes) AS bytes,
       MAX(is_diskbased) AS a_disco,
       MAX(workmem) AS workmem
  FROM svl_query_report
 WHERE query = 2847210
 GROUP BY segment, step, TRIM(label)
 ORDER BY seg_max DESC
 LIMIT 40;

-- ------------------------------------------------------------
-- B5. REDISTRIBUCION: cuantas filas viajaron por la red.
--     El LEFT JOIN de v_xpm_contacto_direccion va por SEIS columnas
--     NULLIF(TRIM(...)) (02_vistas_insumo_edf_views.sql:235-241) y Redshift
--     no puede usar llave de distribucion sobre una expresion.
-- ------------------------------------------------------------
SELECT 'broadcast' AS tipo, SUM(rows) AS filas, SUM(bytes) AS bytes
  FROM stl_bcast WHERE query = 2847210
UNION ALL
SELECT 'distribute', SUM(rows), SUM(bytes)
  FROM stl_dist  WHERE query = 2847210;

-- ------------------------------------------------------------
-- B6. EL PLAN que eligio el motor. La estimacion de filas viene dentro
--     del texto del nodo ("rows=..."): comparar contra las filas reales
--     de B4. Si difieren por ordenes de magnitud, son las estadisticas.
-- ------------------------------------------------------------
SELECT nodeid, parentid, TRIM(plannode) AS nodo, TRIM(info) AS info
  FROM stl_explain
 WHERE query = 2847210
 ORDER BY nodeid;

-- ------------------------------------------------------------
-- B7. CONTEXTO: que mas corrio en esa ventana, por si la cadena se
--     partio en varias consultas y las 19 h no son de una sola.
-- ------------------------------------------------------------
SELECT query, pid, starttime, endtime,
       DATEDIFF(second, starttime, endtime) AS segundos, aborted,
       LEFT(TRIM(querytxt), 120) AS texto
  FROM stl_query
 WHERE starttime BETWEEN '2026-11-30 12:00:00' AND '2026-12-01 09:00:00'
   AND DATEDIFF(second, starttime, endtime) > 60
 ORDER BY segundos DESC
 LIMIT 40;

-- ------------------------------------------------------------
-- B8. FALLBACK si las STL_* salen vacias (vista moderna unificada).
-- ------------------------------------------------------------
SELECT * FROM sys_query_history WHERE query_id = 2847210;

-- ------------------------------------------------------------
-- B9. ESTADO QUE DEJO LA CORRIDA (esto no es diagnostico del motor,
--     es lo que hay que saber antes de relanzar).
--     El FULL trunca unificacion_direccion en el paso 6, ANTES de llamar
--     a la R1 (16_sp_unificacion_ciclo.sql:223 contra :287), de modo que
--     esas tres tablas quedan en CERO y es lo esperado, no un dano.
-- ------------------------------------------------------------
-- CORREGIDO 2026-12-01: 'fecha_inicio' y 'ultimo_error' NO existen. Las
-- columnas reales son fecha_hora_inicio / fecha_hora_fin, y unif_control no
-- guarda el texto del error (11_ddl_unif_control.sql).
SELECT corrida_id, lote, modo, bootstrap, estado,
       fecha_hora_inicio, fecha_hora_fin,
       watermark_anterior, watermark_nuevo,
       relaciones_entrada, personas_distintas, total_unificaciones
  FROM bdm_datos.unif_control
 ORDER BY corrida_id DESC
 LIMIT 5;

SELECT 'unificacion_direccion'     AS tabla, COUNT(*) AS filas FROM bdm_datos.unificacion_direccion
UNION ALL SELECT 'rpu_generada',               COUNT(*) FROM bdm_datos.rpu_generada
UNION ALL SELECT 'direccion_fisica_generada',  COUNT(*) FROM bdm_datos.direccion_fisica_generada
UNION ALL SELECT 'stg_unif_delta_personas',    COUNT(*) FROM bdm_tempo.stg_unif_delta_personas;
-- NOTA: bdm_tempo.stg_regla1_insumo NO EXISTE tras el fallo, y eso es el dato:
-- la sentencia que la creaba es justo la que aborto.

-- ------------------------------------------------------------
-- B10. ANADIDO 2026-12-01, tras leer el B3/B6: cuantas VECES escanea el
--      plan cada relacion. El plan del 2847210 escanea cuatro veces
--      xpm_location_val_contactinformations, xpm_location y xpm, y tres
--      veces el volt_tt de v_xpm_cuenta_bloqueada.
-- ------------------------------------------------------------
SELECT TRIM(plannode) AS nodo, COUNT(*) AS veces
  FROM stl_explain
 WHERE query = 2847210
   AND plannode LIKE '%Seq Scan%'
 GROUP BY TRIM(plannode)
 ORDER BY veces DESC, nodo;

-- ------------------------------------------------------------
-- B11. ANADIDO 2026-12-01: estadisticas de NUESTRAS tablas locales.
--      El B6 nombro dos sin estadisticas: tipo_ubicacion_dir y
--      catalogo_divipola_cabecera. stats_off = 100 significa sin ANALYZE.
-- ------------------------------------------------------------
SELECT "schema", "table", size AS mb, tbl_rows, stats_off, unsorted, diststyle
  FROM svv_table_info
 WHERE "schema" IN ('bdm_datos','bdm_tempo','bdm_stage')
 ORDER BY stats_off DESC, size DESC
 LIMIT 40;
