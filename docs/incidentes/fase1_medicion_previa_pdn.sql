-- ============================================================
-- FASE 1 -- MEDICION PREVIA. Dos numeros que pueden TUMBAR el diseno.
-- Solo SELECT. Cluster de PDN, base dba_rncr_batch (NO 'dba').
-- Lanzar las dos; la primera es un barrido y puede tardar minutos.
-- ============================================================

-- ------------------------------------------------------------
-- M1. EL REPARTO DE BLOQUEADAS EN PDN.
--     El 73,9% esta medido en DEV y la bitacora advierte que ese reparto es
--     una FOTO, no un invariante. Este es el numero que dimensiona
--     stg_base_contacto.
--
--     LECTURA:
--       entran <= 30%  (~500 M o menos) -> diseno ADELANTE
--       entran 30-50%                   -> cabe, pero hay que re-cronometrar
--       entran >  50%  (> 840 M)        -> la tabla no es "la parte pequena":
--                                          el diseno CAMBIA
-- ------------------------------------------------------------
SELECT COUNT(*)                                             AS total,
       SUM(CASE WHEN COALESCE(bloqueado,0) = 1 THEN 1 ELSE 0 END) AS bloqueadas,
       SUM(CASE WHEN COALESCE(bloqueado,0) = 0 THEN 1 ELSE 0 END) AS entran,
       ROUND(100.0 * SUM(CASE WHEN COALESCE(bloqueado,0) = 0 THEN 1 ELSE 0 END)
             / NULLIF(COUNT(*),0), 2)                        AS pct_entran,
       COUNT(DISTINCT CASE WHEN COALESCE(bloqueado,0) = 1
                           THEN cod_dw_persona_ubic END)     AS ubic_bloqueadas_distintas
  FROM bdm_tempo.v_xpm_contacto_direccion;
-- La ultima columna dimensiona stg_ubic_bloqueada.

-- ------------------------------------------------------------
-- M2. ESPACIO LIBRE DEL CLUSTER.
--     part_begin = 0 deja una fila por disco. 'pct_usado' es lo que decide si
--     caben ~440 M filas estrechas (orden de 30-40 GB) MAS los 120 GB que la
--     consulta ya derrama hoy.
--
--     LECTURA:
--       pct_usado < 60%  -> hay sitio
--       60-80%           -> justo: medir el ancho real de la tabla primero
--       > 80%            -> no cabe. El diseno CAMBIA
-- ------------------------------------------------------------
SELECT owner AS nodo,
       COUNT(*)                                    AS discos,
       SUM(capacity)                               AS capacidad_mb,
       SUM(used)                                   AS usado_mb,
       SUM(capacity) - SUM(used)                   AS libre_mb,
       ROUND(100.0 * SUM(used) / NULLIF(SUM(capacity),0), 1) AS pct_usado
  FROM stv_partitions
 WHERE part_begin = 0
 GROUP BY owner
 ORDER BY owner;

-- Y el tamano actual de lo que ya tenemos en los tres esquemas, para comparar.
SELECT "schema",
       SUM(size)     AS mb,
       SUM(tbl_rows) AS filas,
       COUNT(*)      AS tablas
  FROM svv_table_info
 WHERE "schema" IN ('bdm_datos','bdm_tempo','bdm_stage')
 GROUP BY "schema"
 ORDER BY mb DESC;
