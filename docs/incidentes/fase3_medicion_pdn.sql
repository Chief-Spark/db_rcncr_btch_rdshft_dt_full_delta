-- ============================================================
-- FASE 3 -- MEDICION EN PDN. Cuatro bloques, TODOS de solo lectura: tres son
-- EXPLAIN (no ejecutan nada, son gratis) y uno es un COUNT sobre tablas que la
-- Fase 1 ya dejo materializadas.
-- Cluster de PDN, base dba_rncr_batch (NO 'dba').
--
-- PARA QUE SIRVE CADA UNO, que es lo que decide si se toca mas codigo:
--   M1  cierra el gate de la Fase 2 (hoy abierto): cuantos broadcast son los
--       joins de divipola y cuantos son otra cosa.
--   M2  mide el beneficio de la Fase 3 contra la cifra de la Fase 0.
--   M3  desbloquea el PASO 1.7, que sin este numero NO se puede hacer.
--   M4  dimensiona las dos proyecciones nuevas.
-- ============================================================

-- ------------------------------------------------------------
-- M1. DE DONDE SALEN LOS BROADCAST, UNO POR UNO.
--     La Fase 0 conto 29 DS_BCAST_INNER en el plan de la R1, y a la vez midio
--     que los cuatro mapas de divipola son de 884 a 2.856 filas -- "difundirlos
--     no cuesta nada". LAS DOS COSAS NO PUEDEN SER IMPORTANTES A LA VEZ: si los
--     29 broadcast son los de divipola, la Fase 2 no ataca un coste medido y no
--     se hace; si son otra cosa, hay que saber que es.
--     Esto lo contesta sin ejecutar la consulta.
--
--     LECTURA:
--       la mayoria de los DS_BCAST_INNER citan catalogo_divipola_cabecera
--         -> la Fase 2 SI vale, y es lo siguiente
--       la mayoria citan otra relacion
--         -> la Fase 2 NO es la prioridad; se ataca lo que el plan nombre
-- ------------------------------------------------------------
EXPLAIN
SELECT cod_dw_persona_ubic, municipio, departamento, cod_dw_ciudad
  FROM bdm_tempo.v_xpm_contacto_direccion;

-- ------------------------------------------------------------
-- M2. EL PLAN DE LA R1 DESPUES DE LA FASE 3.
--     La Fase 0 dejo la cifra de referencia sobre la forma VIEJA: 29
--     DS_BCAST_INNER y CUATRO escaneos de
--     xpm_location_val_contactinformations en una sola sentencia. Esta es la
--     forma nueva: el driver ya filtrado contra las dos proyecciones.
--     Requisito: que sp_preparar_base_contacto_edf haya corrido para un lote,
--     porque las tres tablas tienen que existir.
--
--     LECTURA:
--       cero escaneos de xpm_* y de volt_tt -> la Fase 3 hizo lo que decia
--       algun escaneo de xpm_*              -> queda una vista sin cablear
-- ------------------------------------------------------------
EXPLAIN
SELECT rpu.cod_dw_persona_ubic, rpu.id_buro_persona, ubi.texto_ubicacion,
       df.complemento, ubi.cod_dw_ciudad, rpu.cod_dw_tipo_ubicacion_dir,
       COALESCE(rc.numero_entidades_reportan, 0) AS numero_entidades_reportan
  FROM bdm_tempo.stg_regla1_driver rpu
  JOIN bdm_tempo.stg_unif_ubic ubi ON rpu.cod_dw_ubic = ubi.cod_dw_ubic
  LEFT JOIN bdm_tempo.stg_unif_dirf df ON rpu.cod_dw_direccion_fisica = df.cod_dw_direccion_fisica
  LEFT JOIN bdm_tempo.stg_reporte_conteo rc ON rpu.cod_dw_persona_ubic = rc.cod_dw_persona_ubic
 GROUP BY 1,2,3,4,5,6,7;

-- ------------------------------------------------------------
-- M3. EL PASO 1.7 DEPENDE DE ESTE NUMERO, Y SIN EL NO SE PUEDE HACER.
--     Las llaves de distribucion no casan: stg_base_contacto va por
--     id_buro_persona y stg_ubic_bloqueada / stg_reporte_conteo por
--     cod_dw_persona_ubic, de modo que cada join base <-> auxiliar
--     redistribuye. El arreglo seria llevar id_buro_persona en la auxiliar y
--     ANADIRLO AL PREDICADO del join, y eso solo es neutro si
--     cod_dw_persona_ubic pertenece a UNA sola persona.
--     M1 de la Fase 1 ya probo que es unico DENTRO de las bloqueadas
--     (275.841.326 = 275.841.326). Aqui se mide en el universo que entra.
--
--     LECTURA:
--       colisiones = 0  -> el predicado extra es un no-op y el paso 1.7 se hace
--       colisiones > 0  -> anadirlo CAMBIARIA el resultado. NO se hace, y se
--                          busca otra via (p. ej. distribuir la base por
--                          cod_dw_persona_ubic y medir que pierde R1)
-- ------------------------------------------------------------
SELECT COUNT(*) AS ubic_con_mas_de_una_persona
  FROM ( SELECT cod_dw_persona_ubic
           FROM bdm_tempo.stg_base_contacto
          GROUP BY cod_dw_persona_ubic
         HAVING COUNT(DISTINCT id_buro_persona) > 1 ) q;

-- ------------------------------------------------------------
-- M4. EL TAMANO DE LAS DOS PROYECCIONES DE LA FASE 3.
--     stg_unif_ubic es una fila por cod_dw_ubic y stg_unif_dirf una por
--     (cod_dw_direccion_fisica, complemento). Si resultan del orden de la base
--     entera, el INNER JOIN de los insumos no tiene lado pequeno y hay que
--     distribuir la base por cod_dw_ubic en vez de por persona.
--     En DEV son 114.703 ubicaciones de 299.575 relaciones (38%).
--
--     LECTURA:
--       ubicaciones / filas por debajo de ~50%  -> hay lado pequeno, va bien
--       cerca del 100%                          -> la proyeccion no reduce y
--                                                  el DISTKEY hay que repensarlo
-- ------------------------------------------------------------
SELECT COUNT(*)                                 AS filas_base,
       COUNT(DISTINCT cod_dw_ubic)              AS ubicaciones,
       COUNT(DISTINCT cod_dw_direccion_fisica)  AS direcciones_fisicas,
       COUNT(DISTINCT id_buro_persona)          AS personas
  FROM bdm_tempo.stg_base_contacto;
