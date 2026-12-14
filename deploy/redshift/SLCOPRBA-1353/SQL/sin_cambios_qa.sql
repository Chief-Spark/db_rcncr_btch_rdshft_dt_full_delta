-- HU SLCOPRBA-1353 | Subtarea SLCOPRBA-1451 (DT)
-- Paquete DT neutralizado para el paso a QA (14-dic-2026).
-- La corrida FULL (Unificacion, Ordenamiento, Novedades) NO se ejecuta desde
-- Jenkins: el DPLY corre dos veces y en PROD la Unificacion FULL tardo ~35 h.
-- El FULL se lanza desde el Framework Batch. UTF-8 sin BOM.
-- Consulta de solo lectura con nombre schema.objeto: el pipeline la necesita
-- para saber que esquema fotografiar (REDSHIFT:328 con un SELECT 1 a secas).
SELECT COUNT(*) AS filas FROM bdm_datos.unif_control;
