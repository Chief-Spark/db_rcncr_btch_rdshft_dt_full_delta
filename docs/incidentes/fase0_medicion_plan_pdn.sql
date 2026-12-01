-- ============================================================
-- FASE 0 -- MEDICION. Incidente del 2026-12-01 (query 2847210).
--
-- NO TOCA NADA: solo SELECT y EXPLAIN. Ningun CREATE, INSERT, UPDATE,
-- DELETE ni TRUNCATE. No necesita CHG.
--
-- PARA QUE SIRVE: hay tres decisiones que hoy son hipotesis y que estos
-- numeros cierran. Sin ellos, cualquier cambio de codigo es adivinar.
--
--   F0-1  -> decide si la Fase 1 (mapa de ciudad) es viable
--   F0-2  -> sustituye las estimaciones del plan por conteos reales
--   F0-3  -> dice si sp_unificacion_r2_preparar_insumo tiene el mismo defecto
--   F0-4  -> dice en que paso se fueron las 17,6 h
--
-- COMO SE LANZA
--   * Cluster de PDN, base dba_rncr_batch (NO 'dba', que es donde abre DBeaver).
--   * UNO A UNO, y NUNCA con la cadena corriendo. F0-1 y F0-2 son barridos
--     sobre relaciones de miles de millones de filas: pueden tardar minutos.
--   * F0-3 son EXPLAIN: no ejecutan nada y son instantaneos. Si hay prisa,
--     empezar por ahi.
--   * F0-4 lee STL_*, que se purgan en pocos dias: tiene fecha de caducidad.
-- ============================================================


-- ============================================================
-- F0-1. EL NUMERO QUE DECIDE LA FASE 1
--   La Fase 1 reemplaza los CUATRO LEFT JOIN por expresion contra
--   catalogo_divipola_cabecera (02_vistas_insumo_edf_views.sql:248-279) por UN
--   join por columna contra un mapa pequeno en DISTSTYLE ALL.
--   Ese mapa tiene una fila por par (municipio, departamento) CRUDO.
--
--   LECTURA:
--     pares_distintos  <    100.000  -> cabe en DISTSTYLE ALL. Fase 1 ADELANTE.
--     pares_distintos  entre 100 mil y 1 M -> cabe, pero hay que medir el
--                                   ancho; probablemente DISTSTYLE ALL sigue
--                                   siendo mejor que cuatro broadcast.
--     pares_distintos  >      1 M    -> el mapa NO es pequeno: la Fase 1 cambia
--                                   de forma y hay que replantearla.
-- ============================================================
SELECT COUNT(*) AS pares_distintos
  FROM ( SELECT DISTINCT
                NULLIF(TRIM(COALESCE(
                    NULLIF(TRIM(ci."location.val.contactinformations.val.standardizedmunicipality"::VARCHAR), ''),
                    NULLIF(TRIM(ci."location.val.contactinformations.val.cityname"::VARCHAR), '')
                )), '') AS municipio,
                NULLIF(TRIM(COALESCE(
                    NULLIF(TRIM(ci."location.val.contactinformations.val.standardizeddepartment"::VARCHAR), ''),
                    NULLIF(TRIM(ci."location.val.contactinformations.val.statename"::VARCHAR), '')
                )), '') AS departamento
           FROM ds_dba_rncr_batch.edf_views.xpm_location_val_contactinformations ci
          WHERE NULLIF(TRIM(ci."location.val.contactinformations.val.contacttype"::VARCHAR), '')
                IN ('1','2','3','7','8') ) x;

-- El catalogo contra el que hoy se difunde, para comparar tamanos.
SELECT COUNT(*)                         AS filas_catalogo,
       COUNT(DISTINCT clave_ciudad)     AS claves_ciudad,
       COUNT(DISTINCT tipo_clave)       AS tipos_clave
  FROM bdm_datos.catalogo_divipola_cabecera;


-- ============================================================
-- F0-2. EL VOLUMEN REAL, QUE HOY SOLO TENEMOS ESTIMADO
--   Las cifras de la bitacora (3.475.527.304 contactos, 939.906.682
--   ubicaciones, 126.857.990 cuentas bloqueadas) salen del PLAN, no de un
--   COUNT(*). Esto las convierte en medicion.
--   LANZAR DE UNA EN UNA: el motor para en el primer error y una relacion
--   enmascarada abortaria el resto.
-- ============================================================
SELECT COUNT(*) AS xpm                FROM ds_dba_rncr_batch.edf_views.xpm;
SELECT COUNT(*) AS xpm_location       FROM ds_dba_rncr_batch.edf_views.xpm_location;
SELECT COUNT(*) AS contactinformations FROM ds_dba_rncr_batch.edf_views.xpm_location_val_contactinformations;
SELECT COUNT(*) AS counterparties     FROM ds_dba_rncr_batch.edf_views.xpm_counterparties;
SELECT COUNT(*) AS bestaccounts       FROM ds_dba_rncr_batch.edf_views.xpm_bestaccounts;

-- Y el tamano de lo que la Fase 3 tendria que aterrizar.
-- Si esto sale en el orden de los mil millones, la Fase 3 queda descartada
-- por disco y por tiempo, y el alcance se cierra en las Fases 1 y 2.
SELECT COUNT(*) AS filas_contacto_direccion
  FROM bdm_tempo.v_xpm_contacto_direccion;


-- ============================================================
-- F0-3. EL PLAN DE LAS DOS SENTENCIAS. NO EJECUTAN NADA.
--   Son copia literal del cuerpo de los dos SP, con el predicado de alcance
--   colapsado a su forma de FULL -- que es como corre PDN
--   (run_reconocer_e2e_real_full.sql:60,63,69): en FULL
--   "p_modo = 'FULL' OR EXISTS (...)" es TRUE y el EXISTS no poda nada.
--
--   QUE BUSCAR EN LA SALIDA:
--     * cuantos "DS_BCAST_INNER" aparecen        -> son los joins que difunden
--     * cuantas veces sale "Seq Scan ... xpm_location_val_contactinformations"
--     * el "rows=" del nodo mas alto             -> si es absurdo, estadisticas
--     * la cabecera "Tables missing statistics"
-- ============================================================

-- F0-3a. sp_unificacion_r1_preparar_insumo.sql:37-133  (la que aborto)
EXPLAIN
SELECT
    rpu.cod_dw_persona_ubic,
    rpu.id_buro_persona,
    ubi.texto_ubicacion,
    df.complemento,
    ubi.cod_dw_ciudad,
    rpu.cod_dw_tipo_ubicacion_dir,
    COALESCE(ciiu.cod_act_econo_ciiu_fte, '') AS cod_act_econo_ciiu_fte,
    COALESCE(COUNT(DISTINCT rep.id_buro_suscriptor), 0) AS numero_entidades_reportan,
    tud.descripcion_tipo_ubicacion_dir AS tipo_direccion
FROM bdm_tempo.v_xpm_relacion_persona_ubicacion rpu
JOIN bdm_tempo.v_xpm_ubicacion_estandarizada ubi
  ON rpu.cod_dw_ubic = ubi.cod_dw_ubic
LEFT JOIN bdm_tempo.v_xpm_direccion_fisica df
  ON rpu.cod_dw_direccion_fisica = df.cod_dw_direccion_fisica
LEFT JOIN bdm_tempo.v_xpm_reporte_relacion_persona_ubica rep
  ON rpu.cod_dw_persona_ubic = rep.cod_dw_persona_ubic
LEFT JOIN bdm_tempo.v_xpm_ciiu_persona ciiu
  ON rpu.id_buro_persona = ciiu.id_buro_persona
LEFT JOIN bdm_datos.tipo_ubicacion_dir tud
  ON rpu.cod_dw_tipo_ubicacion_dir = tud.cod_dw_tipo_ubicacion_dir
WHERE 1 = 1
  AND rpu.ind_unificacion IS NULL
  AND COALESCE(rpu.bloqueado, 0) = 0
GROUP BY 1,2,3,4,5,6,7,9;

-- F0-3b. sp_unificacion_r2_preparar_insumo.sql:38-149  (la que NUNCA corrio)
--   HIPOTESIS a confirmar o tumbar: mismo perfil que la anterior. Une las
--   MISMAS cuatro vistas hermanas y agrupa por doce columnas en vez de ocho.
EXPLAIN
SELECT
    rpu.cod_dw_persona_ubic,
    rpu.cod_pin_persona,
    rpu.id_buro_persona,
    rpu.cod_dw_tipo_ubicacion_dir,
    rpu.cod_dw_ubic,
    ubi.texto_ubicacion,
    rpu.cod_dw_direccion_fisica,
    df.complemento,
    ubi.cod_dw_ciudad AS cod_dw_municipio,
    COALESCE(COUNT(DISTINCT rep.id_buro_suscriptor), 0) AS numero_entidades_reportan,
    rpu.fecha_relacion_persona_ubicaci,
    rpu.cod_tipo_ident_fte,
    rpu.lote
FROM bdm_tempo.v_xpm_relacion_persona_ubicacion rpu
JOIN bdm_tempo.v_xpm_ubicacion_estandarizada ubi
  ON rpu.cod_dw_ubic = ubi.cod_dw_ubic
LEFT JOIN bdm_tempo.v_xpm_direccion_fisica df
  ON rpu.cod_dw_direccion_fisica = df.cod_dw_direccion_fisica
LEFT JOIN bdm_tempo.v_xpm_reporte_relacion_persona_ubica rep
  ON rpu.cod_dw_persona_ubic = rep.cod_dw_persona_ubic
WHERE 1 = 1
  AND rpu.ind_unificacion IS NULL
  AND COALESCE(rpu.bloqueado, 0) = 0
GROUP BY 1,2,3,4,5,6,7,8,9,11,12,13;

-- F0-3c. La vista raiz, sola. Es la que lleva los CINCO joins por expresion:
--   cuatro contra subconsultas de catalogo_divipola_cabecera y uno contra
--   v_xpm_cuenta_bloqueada por SEIS columnas NULLIF(TRIM(...)).
--   Si aqui ya salen cinco DS_BCAST_INNER, la Fase 1 esta justificada sin
--   mirar nada mas.
EXPLAIN SELECT * FROM bdm_tempo.v_xpm_contacto_direccion;


-- ============================================================
-- F0-4. DONDE SE FUERON LAS 17,6 HORAS
--   Corregido respecto de la primera version: 'label' tiene que ir en el
--   GROUP BY. Si esto sale vacio, las STL_* ya se purgaron o el usuario no es
--   el que lanzo la consulta (un no-superusuario solo ve las suyas).
-- ============================================================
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
 LIMIT 20;

-- Cuantas veces escanea el plan cada relacion (confirma las 4 relecturas).
SELECT TRIM(plannode) AS nodo, COUNT(*) AS veces
  FROM stl_explain
 WHERE query = 2847210
   AND plannode LIKE '%Seq Scan%'
 GROUP BY TRIM(plannode)
 ORDER BY veces DESC, nodo;

-- Que tablas NUESTRAS estan sin ANALYZE (stats_off = 100 es sin estadisticas).
SELECT "schema", "table", size AS mb, tbl_rows, stats_off, unsorted, diststyle
  FROM svv_table_info
 WHERE "schema" IN ('bdm_datos','bdm_tempo','bdm_stage')
   AND stats_off > 0
 ORDER BY stats_off DESC, size DESC
 LIMIT 30;
