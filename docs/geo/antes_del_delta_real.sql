-- Foto previa al primer DELTA con dato real. Solo lectura.
-- Sin esto no hay con que comparar: el DELTA NO trunca
-- unificacion_direccion (16_sp_unificacion_ciclo.sql:243 solo corre en FULL),
-- de modo que sus filas se ACUMULAN sobre las del FULL.

-- 1. LA FRONTERA. Es lo que decide el universo del DELTA, y se lee sin
--    acotar por lote (16_sp_unificacion_ciclo.sql:160-169): un watermark
--    adelantado de una corrida manual dejaria ciego al DELTA.
SELECT corrida_id, lote, modo, estado,
       watermark_anterior, watermark_nuevo, relaciones_entrada
  FROM bdm_datos.unif_control ORDER BY corrida_id DESC LIMIT 5;

-- 2. EL RANGO DEL DATO contra esa frontera. La vista vive en bdm_tempo, no
--    en bdm_datos (02_vistas_insumo_edf_views.sql:335), y lee
--    stg_base_contacto, que el SP de la Fase 1 deja por lote: si da
--    "does not exist", es que no hay base de ningun lote y hay que correr
--    antes la cadena. Si el maximo es menor o igual
--    al watermark, la rama por fecha entra VACIA y el DELTA solo recoge la
--    rama nula: eso no es un defecto, es que el origen no se movio.
SELECT MIN(fecha_relacion_persona_ubicaci) AS fecha_min,
       MAX(fecha_relacion_persona_ubicaci) AS fecha_max,
       COUNT(*)                            AS relaciones,
       SUM(CASE WHEN fecha_relacion_persona_ubicaci IS NULL THEN 1 ELSE 0 END) AS sin_fecha
  FROM bdm_tempo.v_xpm_relacion_persona_ubicacion;

-- 3. la salida de la Unificacion AHORA (el DELTA suma sobre esto)
SELECT unifica_atributos AS regla, COUNT(*) FROM bdm_datos.unificacion_direccion
 GROUP BY 1 ORDER BY 1;

-- 4. las siete MAT ahora
SELECT 'actividad_economica' t, COUNT(*) c FROM bdm_datos.mat_info_actividad_economica
UNION ALL SELECT 'ubicacion',       COUNT(*) FROM bdm_datos.mat_info_ubicacion
UNION ALL SELECT 'contactabilidad', COUNT(*) FROM bdm_datos.mat_info_contactabilidad
UNION ALL SELECT 'ubicacion_agreg', COUNT(*) FROM bdm_datos.mat_ubicacion_agregada
UNION ALL SELECT 'info_basica',     COUNT(*) FROM bdm_datos.mat_info_basica
UNION ALL SELECT 'punto_interes',   COUNT(*) FROM bdm_datos.mat_info_punto_interes
UNION ALL SELECT 'movilidad',       COUNT(*) FROM bdm_datos.mat_info_movilidad;

-- 5. los tiempos del FULL, que es la linea base a batir
SELECT etapa, estado, DATEDIFF(second, fecha_hora_inicio, fecha_hora_fin) AS seg
  FROM bdm_datos.unif_control_etapa
 WHERE corrida_id = (SELECT MAX(corrida_id) FROM bdm_datos.unif_control)
 ORDER BY fecha_hora_inicio;
