-- 1. EL QUE DECIDE: el lote tiene que decir 'cargado'
SELECT lote, estado, fase_fallo, conteo_esperado, conteo_cargado, ultimo_error
  FROM bdm_datos.geo_lote_control ORDER BY lote;

-- 2. el reparto que escribio el cargador (esperado: M 102992 / U 39445)
SELECT status_match, estado_geo, COUNT(*)
  FROM bdm_datos.geo_atributos WHERE lote = 1
 GROUP BY 1, 2 ORDER BY 1, 2;

-- 3. las distancias (esperado: 308976) y punto de interes, que es el objetivo
SELECT 'geo_distancias' t, COUNT(*) c FROM bdm_datos.geo_distancias
UNION ALL SELECT 'mat_punto_interes', COUNT(*) FROM bdm_datos.mat_info_punto_interes;

-- 4. las siete MAT
SELECT 'actividad_economica' t, COUNT(*) c FROM bdm_datos.mat_info_actividad_economica
UNION ALL SELECT 'ubicacion',       COUNT(*) FROM bdm_datos.mat_info_ubicacion
UNION ALL SELECT 'contactabilidad', COUNT(*) FROM bdm_datos.mat_info_contactabilidad
UNION ALL SELECT 'ubicacion_agreg', COUNT(*) FROM bdm_datos.mat_ubicacion_agregada
UNION ALL SELECT 'info_basica',     COUNT(*) FROM bdm_datos.mat_info_basica
UNION ALL SELECT 'punto_interes',   COUNT(*) FROM bdm_datos.mat_info_punto_interes
UNION ALL SELECT 'movilidad',       COUNT(*) FROM bdm_datos.mat_info_movilidad;

-- 5. lo que GEO aporto a la Unificacion: la regla 3 tiene que subir
SELECT unifica_atributos AS regla, COUNT(*)
  FROM bdm_datos.unificacion_direccion GROUP BY 1 ORDER BY 1;

-- 6. el tipo de punto de interes. 'tipo' es el codigo homologado del
--    catalogo catalogo_hom_tipo_pto_int; descripcion_tipo_punto_interes es
--    el valor CRUDO que vino en el archivo (38_ddl_nov_punto_interes.sql).
SELECT descripcion_tipo_punto_interes, tipo, COUNT(*)
  FROM bdm_datos.mat_info_punto_interes GROUP BY 1, 2 ORDER BY 3 DESC;

-- 7. la prueba de que no se repitio el trabajo: cuantos lotes GEO hay
SELECT COUNT(*) AS lotes_geo, SUM(CASE WHEN estado='cargado' THEN 1 ELSE 0 END) AS cargados
  FROM bdm_datos.geo_lote_control;
