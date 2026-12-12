-- ============================================================
-- FASE 4 -- VERIFICACION EN DEV, CON DATO REAL
--
-- El MISMO archivo se corre DOS veces: una ANTES de desplegar y otra
-- DESPUES de correr run_reconocer_e2e_real_full.sql. Se comparan las dos
-- salidas. Todo es de solo lectura.
--
-- Cluster de DEV, base dba_rncr_batch (NO 'dba').
--
-- NO SE PRUEBA EN EL BANCO Y NO ES UN DEFECTO: usa LISTAGG y
-- DATEDIFF(second, ...), que son de Redshift. PostgreSQL rechaza las dos.
-- El DATEDIFF con ese literal ya corrio en PDN el 9 de diciembre.
--
-- POR QUE EN DEV Y NO EN PDN: la cadena real entera son 263 s alli y 26,5 h
-- aqui. DEV tiene dato de verdad -- 299.575 relaciones, 58.878 personas --,
-- de modo que prueba que nada se rompio. Lo que NO prueba es el beneficio:
-- con 73 s de regla2 el ahorro no es observable, y un plan no se reproduce
-- en un ambiente donde todo cabe en memoria (leccion del 1 de diciembre).
--
-- QUE SE ESPERA DE CADA TANDA:
--   TANDA A (ANALYZE + poda de la R2): los bloques 1, 2, 3 y 4 IDENTICOS.
--     Si se mueve uno, se revierte.
--   TANDA B (el canal de Novedades): el bloque 5 CAMBIA a proposito y los
--     bloques 1, 2 y 3 siguen IDENTICOS. Si la Unificacion se mueve tras la
--     tanda B, el UNION ALL se filtro donde no debia: parar en seco.
-- ============================================================

SELECT '1. UNIFICACION -- resumen por regla' AS bloque;

-- unifica_atributos sella la regla: 1 = R1, 2 = R2, 3 = R3 (literal del
-- INSERT de cada _persist). En DEV la ultima medicion dio 19 filas:
-- R1 cero, R2 dos, R3 diecisiete.
SELECT COUNT(*)                                                  AS filas,
       SUM(CASE WHEN unifica_atributos = 1 THEN 1 ELSE 0 END)    AS r1,
       SUM(CASE WHEN unifica_atributos = 2 THEN 1 ELSE 0 END)    AS r2,
       SUM(CASE WHEN unifica_atributos = 3 THEN 1 ELSE 0 END)    AS r3,
       COUNT(DISTINCT lote)                                      AS lotes
  FROM bdm_datos.unificacion_direccion;

SELECT '2. UNIFICACION -- el detalle entero (la comparacion exacta)' AS bloque;

-- Con ~19 filas cabe entero, y es lo unico que prueba fila a fila que la
-- poda no se comio una unificacion. Si crece mucho, se cambia por la huella
-- del bloque 2b.
SELECT cod_dw_persona_ubic, cod_dw_direccion_unificada,
       unifica_atributos, severidad, lote
  FROM bdm_datos.unificacion_direccion
 ORDER BY cod_dw_persona_ubic, cod_dw_direccion_unificada;

SELECT '2b. UNIFICACION -- huella, por si el detalle no cabe' AS bloque;

-- LISTAGG topa en 64 KB. Con 19 filas sobra; si algun dia no cabe, el
-- sustituto es SUM de hashes por fila.
SELECT COUNT(*) AS filas,
       MD5(LISTAGG(cod_dw_persona_ubic || '|' || cod_dw_direccion_unificada
                   || '|' || unifica_atributos, ',')
             WITHIN GROUP (ORDER BY cod_dw_persona_ubic,
                                    cod_dw_direccion_unificada)) AS huella
  FROM bdm_datos.unificacion_direccion;

SELECT '3. EL CENSO -- la medida sensible de la poda' AS bloque;

-- ESTE ES EL BLOQUE QUE MANDA, no el 1. En DEV la Unificacion produce 19
-- filas y eso da poca senal; el censo cuenta 78.188 grupos.
--
-- DOS CUBOS QUE HAY QUE MIRAR UNO POR UNO:
--   'sin pareja posible (un solo complemento en el grupo)'
--      es justo lo que la poda deja de barrer. Con la Fase 4 ya no sale de
--      stg_regla2_e2 sino de stg_regla2_poda, que se cuenta ANTES de podar.
--      TIENE QUE DAR EL MISMO NUMERO. Si cae, la medida se perdio.
--   'sin resolver, tenia pareja posible <- BRECHA'
--      si SUBE, la poda saco a alguien que si tenia pareja. Es el peor caso
--      y es exactamente para lo que el censo existe.
--
-- OJO: en la via real el censo NO se trunca -- se acumula corrida a corrida
-- (en QA 175 filas eran ~5 corridas). Por eso se agrupa por lote.
SELECT lote, modo, n_id, escenario, direcciones, personas
  FROM bdm_datos.unif_escenario_censo
 ORDER BY lote, escenario;

SELECT '4. TIEMPOS POR ETAPA -- la linea base' AS bloque;

-- Los conteos de esta tabla son 0 literal: son marcadores. Los estados y
-- los tiempos SI son reales.
-- Referencia de PDN (7 dic): regla1 4.511 s, regla2 75.718 s, geo 1.429 s,
-- regla3 13.719 s. En DEV la cadena entera son 263 s.
SELECT lote, etapa, estado,
       fecha_hora_inicio, fecha_hora_fin,
       DATEDIFF(second, fecha_hora_inicio, fecha_hora_fin) AS segundos
  FROM bdm_datos.unif_control_etapa
 ORDER BY fecha_hora_inicio;

SELECT '5. EL CANAL -- lo que la TANDA B tiene que mover' AS bloque;

-- ANTES de la tanda B tiene que dar SOLO 'DIR' y 'TEL', cero 'CEL' y cero
-- 'EMAIL'. Y ese 'TEL' son DIRECCIONES judiciales y comerciales: la clase
-- sale de cod_dw_tipo_ubicacion, que es el tipo de DIRECCION renombrado
-- (02_vistas_insumo_edf_views.sql:472), leido como si fuera el catalogo de
-- canal del legado (sp_novedades_ubicacion_edf.sql:222-226).
-- DESPUES tienen que salir las cuatro, y el dato de cada una con la forma
-- de su canal.
SELECT clase, COUNT(*) AS filas, COUNT(DISTINCT info_basica) AS personas
  FROM bdm_datos.mat_info_ubicacion
 GROUP BY 1
 ORDER BY 1;

SELECT '5b. EL CANAL -- una muestra, para ver el DATO' AS bloque;

-- Es la consulta que destapo el defecto: clase = 'TEL' con una direccion
-- dentro. Despues de la tanda B, un TEL tiene que traer un numero.
SELECT clase, dato, ciudad, departamento
  FROM bdm_datos.mat_info_ubicacion
 WHERE clase <> 'DIR'
 LIMIT 20;

SELECT '6. LAS SIETE TABLAS DOMINIO -- el radio de impacto' AS bloque;

-- La tanda A no puede mover ninguna. La tanda B mueve mat_info_ubicacion y
-- mat_ubicacion_agregada, que particiona por (info_basica, ubicacion_clase)
-- y hasta hoy solo veia una clase util.
SELECT 'mat_info_ubicacion'           AS tabla, COUNT(*) AS filas FROM bdm_datos.mat_info_ubicacion
UNION ALL SELECT 'mat_info_actividad_economica', COUNT(*) FROM bdm_datos.mat_info_actividad_economica
UNION ALL SELECT 'mat_ubicacion_agregada',       COUNT(*) FROM bdm_datos.mat_ubicacion_agregada
UNION ALL SELECT 'mat_info_basica',              COUNT(*) FROM bdm_datos.mat_info_basica
UNION ALL SELECT 'mat_info_contactabilidad',     COUNT(*) FROM bdm_datos.mat_info_contactabilidad
UNION ALL SELECT 'mat_info_movilidad',           COUNT(*) FROM bdm_datos.mat_info_movilidad
UNION ALL SELECT 'mat_info_punto_interes',       COUNT(*) FROM bdm_datos.mat_info_punto_interes
ORDER BY 1;
