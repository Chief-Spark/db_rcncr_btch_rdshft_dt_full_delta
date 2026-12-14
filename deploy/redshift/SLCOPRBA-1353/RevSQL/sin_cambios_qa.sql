-- HU SLCOPRBA-1353 | Subtarea SLCOPRBA-1451 (DT)
-- Rollback 1:1 de sin_cambios_qa.sql: no hay nada que revertir.
-- Mismo basename que el archivo de SQL/ (REDSHIFT:219). UTF-8 sin BOM.
-- Consulta de solo lectura con nombre schema.objeto: el pipeline la necesita
-- para saber que esquema fotografiar (REDSHIFT:328 con un SELECT 1 a secas).
SELECT COUNT(*) AS filas FROM bdm_datos.unif_control;
