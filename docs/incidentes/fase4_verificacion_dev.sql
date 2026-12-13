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

SELECT '5c. EL CANAL -- LA FORMA DEL DATO, que es la pregunta de fondo' AS bloque;

-- ESTE ES EL BLOQUE QUE CONTESTA "en canal TEL salen telefonos?". No mira
-- muestras: cuenta cuantas filas de cada clase traen un dato con la forma de
-- su canal.
--   DIR   -> tiene letras (una direccion las tiene; un numero no)
--   TEL   -> SOLO digitos, 7 o 10 de ellos (desde 2021 los fijos
--            colombianos son 60X de 10 digitos; los de 7 son de antes)
--   CEL   -> SOLO digitos, 10, empezando por 3
--   EMAIL -> lleva arroba
-- fuera_de_forma TIENE QUE DAR 0 EN LAS CUATRO. Antes de la tanda B el TEL
-- daba el 100 % fuera de forma, porque su dato era una direccion.
SELECT clase,
       COUNT(*)                                                      AS filas,
       SUM(CASE WHEN clase = 'DIR'   AND dato ~ '[A-Za-z]'       THEN 1
                WHEN clase = 'TEL'   AND dato ~ '^[0-9]{7}$'     THEN 1
                WHEN clase = 'TEL'   AND dato ~ '^[0-9]{10}$'    THEN 1
                WHEN clase = 'CEL'   AND dato ~ '^3[0-9]{9}$'    THEN 1
                WHEN clase = 'EMAIL' AND dato LIKE '%@%'         THEN 1
                ELSE 0 END)                                           AS en_forma,
       SUM(CASE WHEN clase = 'DIR'   AND dato ~ '[A-Za-z]'       THEN 0
                WHEN clase = 'TEL'   AND dato ~ '^[0-9]{7}$'     THEN 0
                WHEN clase = 'TEL'   AND dato ~ '^[0-9]{10}$'    THEN 0
                WHEN clase = 'CEL'   AND dato ~ '^3[0-9]{9}$'    THEN 0
                WHEN clase = 'EMAIL' AND dato LIKE '%@%'         THEN 0
                ELSE 1 END)                                           AS fuera_de_forma
  FROM bdm_datos.mat_info_ubicacion
 GROUP BY 1
 ORDER BY 1;

SELECT '5d. EL CANAL -- la llave sigue siendo unica?' AS bloque;

-- EL RIESGO NUMERO UNO DE LA TANDA B. Hasta hoy mat_info_ubicacion.id era el
-- cod_dw_persona_ubic de la direccion; con los canales como filas, un
-- telefono y su direccion compartirian ese valor y el id dejaria de ser
-- unico -- y el cargador hace UPSERT por id. Por eso los canales llevan
-- cod_dw_contacto_propio (D-ORD-10).
-- repetidos TIENE QUE DAR 0, antes y despues.
SELECT COUNT(*)                     AS filas,
       COUNT(DISTINCT id)           AS ids_distintos,
       COUNT(*) - COUNT(DISTINCT id) AS repetidos
  FROM bdm_datos.mat_info_ubicacion;

SELECT '5e. UBICACION AGREGADA -- el reparto por clase' AS bloque;

-- EL GRANO NO ES (info_basica, ubicacion_clase), QUE ES LO QUE ESTA LINEA
-- DECIA: sp_novedades_ubi_agregada_edf.sql:141 agrupa por siete columnas --
-- (tipo_identificacion, numero_identificacion, info_basica, dato,
--  codigo_dane, ciudad, departamento). Con cuatro clases en vez de una util
-- tiene que CRECER; el reparto se lee con el bloque 5f, que dice DONDE nace
-- el exceso.
SELECT ubicacion_clase, COUNT(*) AS filas,
       COUNT(DISTINCT info_basica) AS personas
  FROM bdm_datos.mat_ubicacion_agregada
 GROUP BY 1
 ORDER BY 1;

SELECT '5f. DE DONDE SALE EL EXCESO DE LA AGREGADA -- etapa 2 contra su grano' AS bloque;

-- EL BLOQUE 5e DEJO UNA DISCREPANCIA ABIERTA (2026-12-13): la agregada trae
-- 290.832 filas y mat_info_ubicacion 254.515. DIR cuadra EXACTO
-- (83.672 = 83.672) y los tres canales no: EMAIL +26.974, TEL +18.796,
-- CEL +6.155. Que DIR cuadre al digito descarta que el cargador acumule
-- corridas viejas: reconstruye. Luego el exceso nace ANTES, en la etapa 2.
--
-- LAS DOS ETAPAS SON RAMAS DISTINTAS DEL MISMO SP: la 9 alimenta
-- mat_info_ubicacion y la 2 alimenta mat_ubicacion_agregada
-- (30_ddl_novedades.sql, los dos contratos). Este bloque mide la 2.
--
-- EL GRANO DE LA AGREGADA SON SIETE COLUMNAS, no (info_basica, clase):
-- sp_novedades_ubi_agregada_edf.sql:141 agrupa por
-- (tipo_identificacion, numero_identificacion, info_basica, dato,
--  codigo_dane, ciudad, departamento).
--
-- OJO: la etapa 2 sobrevive a la corrida porque deploy.par de dt ya no corre
-- reset_mock.sql. Si sale en 0 filas, hay que relanzar el e2e real antes de
-- leer nada de aqui.
SELECT COUNT(*)                                    AS filas_etapa2,
       COUNT(DISTINCT id)                          AS ids_distintos,
       COUNT(DISTINCT tipo_identificacion || '|' || numero_identificacion
                   || '|' || info_basica  || '|' || COALESCE(dato, '')
                   || '|' || COALESCE(codigo_dane, '')
                   || '|' || COALESCE(ciudad, '')
                   || '|' || COALESCE(departamento, ''))  AS en_el_grano_agregada
  FROM bdm_tempo.stg_nov_ubica_etapa_2;

-- Y el reparto por clase, que la etapa 2 no lleva: se trae de la 9 por id.
-- Va contra un SELECT DISTINCT y no contra la tabla, para no multiplicar.
SELECT COALESCE(e9.clase, '(sin clase en etapa 9)')  AS clase,
       COUNT(*)                                      AS filas_etapa2,
       COUNT(DISTINCT e2.tipo_identificacion || '|' || e2.numero_identificacion
                   || '|' || e2.info_basica  || '|' || COALESCE(e2.dato, '')
                   || '|' || COALESCE(e2.codigo_dane, '')
                   || '|' || COALESCE(e2.ciudad, '')
                   || '|' || COALESCE(e2.departamento, ''))  AS en_el_grano_agregada
  FROM bdm_tempo.stg_nov_ubica_etapa_2 e2
  LEFT JOIN (SELECT DISTINCT id, clase FROM bdm_tempo.stg_nov_ubica_etapa_9) e9
         ON e9.id = e2.id
 GROUP BY 1
 ORDER BY 1;

-- COMO SE LEE, Y ES BINARIO:
--   si en_el_grano_agregada de un canal YA trae su exceso (EMAIL ~103.675,
--   TEL ~36.672), la multiplicacion esta en la etapa 2 -- y el sitio a mirar
--   es su INNER JOIN de reportes, que la tanda B cambio de e9.id a
--   cod_dw_persona_ubic_dir;
--   si la etapa 2 cuadra con mat_info_ubicacion (EMAIL ~83.405,
--   TEL ~20.522), el exceso lo introduce sp_novedades_ubi_agregada_edf y hay
--   que mirar sus nueve GROUP BY, no la etapa 2.
-- NO SE ABRE TRABAJO NI SE TOCA CODIGO ANTES DE TENER ESTE NUMERO.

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

SELECT '5g. LA AGREGADA TRAS EL AJUSTE B3 -- filas contra llaves, SIN JOIN' AS bloque;

-- EL CRITERIO DEL AJUSTE DEL 2026-12-13 (pgm SLCOPRBA-1450: latitud, longitud
-- y zona en NULL para las filas de canal). Se corre DESPUES de
--   TRUNCATE TABLE bdm_datos.mat_ubicacion_agregada;
-- y de un FULL por el Framework: sin el truncate, el residuo del DELETE por
-- severidad = 1 mezcla los DOS defectos y el numero no dice cual cerro.
--
-- SE MIDE CON COUNT(*) CONTRA COUNT(DISTINCT llave) EN LA MISMA TABLA, nunca
-- con un JOIN contra etapa_final: el lado derecho no es unico por esa llave
-- -- que es justo lo que se mide -- y el COUNT(*) sale inflado 21x. Ya se
-- pago el 2026-12-13.
--
-- VERDE = filas igual a llaves en las CUATRO clases. DIR tiene que quedarse
-- clavado en 83.672/83.672: el ajuste no toca su rama.
SELECT ubicacion_clase,
       COUNT(*)  AS filas,
       COUNT(DISTINCT info_basica || '|' || tipo_identificacion
                   || '|' || numero_identificacion
                   || '|' || COALESCE(ubicacion_dato, '')
                   || '|' || COALESCE(ubicacion_codigodane, '')
                   || '|' || COALESCE(ubicacion_ciudad, '')
                   || '|' || COALESCE(ubicacion_departamento, ''))  AS llaves
  FROM bdm_datos.mat_ubicacion_agregada
 GROUP BY 1
 ORDER BY 1;

-- Y las tres columnas que el ajuste pone en NULL: en los canales tienen que
-- salir en CERO no nulas, y en DIR intactas.
SELECT ubicacion_clase,
       COUNT(*)                                    AS filas,
       COUNT(ubicacion_latitud)                    AS con_latitud,
       COUNT(ubicacion_longitud)                   AS con_longitud,
       COUNT(ubicacion_zona)                       AS con_zona
  FROM bdm_datos.mat_ubicacion_agregada
 GROUP BY 1
 ORDER BY 1;

-- Y mat_info_ubicacion NO se puede mover: 254.515 filas, 254.515 ids, cero
-- repetidos. Si cambia, el UNION ALL de B3 toco lo que no debia.
SELECT COUNT(*)            AS filas,
       COUNT(DISTINCT id)  AS ids,
       COUNT(*) - COUNT(DISTINCT id) AS repetidos
  FROM bdm_datos.mat_info_ubicacion;

-- ============================================================
-- 5h. DE DONDE SACAMOS EL INDICATIVO SI EDF NO LO PUBLICA (2026-12-13)
--
-- CONTEXTO: 'indicativo' sale en NULL (sp_novedades_ubicacion_edf.sql:605)
-- porque el legado lo lee de V_TELEFONO_FIJO.COD_AREA uniendo por
-- cod_dw_telefono (Novedad.sql:7968), un surrogate del DWH de Teradata que
-- edf_views no publica ni va a publicar.
--
-- HIPOTESIS A MEDIR: desde 2022 el fijo colombiano son 10 digitos, 60X mas
-- siete, de modo que el indicativo YA VIAJA DENTRO del numero y se deriva sin
-- catalogo. El LTRIM(...,'0') de 03_vistas_contacto_canal_edf_views.sql:66
-- no lo estorba, porque 60X no empieza por cero.
--
-- ESTO NO CABLEA NADA: decide si la via 1 cubre el universo o hace falta el
-- plan B (mapa departamento -> indicativo del plan de numeracion de la CRC,
-- que se toma de la fuente oficial y nunca de memoria: un mapa inventado
-- seria una divergencia disfrazada de columna poblada, como F3-09).
-- Las tres consultas son de solo lectura.
-- ============================================================

-- 5h-1. El reparto por forma. 'DERIVABLE' es lo que la via 1 resuelve sola.
SELECT CASE WHEN dato !~ '^[0-9]+$'         THEN 'no numerico'
            WHEN LEN(dato) = 10 AND LEFT(dato, 2) = '60' THEN 'DERIVABLE: 10 digitos 60X'
            WHEN LEN(dato) = 10                          THEN '10 digitos, no empieza 60'
            WHEN LEN(dato) = 7                           THEN '7 digitos: formato viejo, sin indicativo'
            ELSE 'otro largo: ' || CAST(LEN(dato) AS VARCHAR)
       END                                   AS forma,
       COUNT(*)                              AS filas,
       COUNT(DISTINCT dato)                  AS numeros_distintos
  FROM bdm_datos.mat_info_ubicacion
 WHERE clase = 'TEL'
 GROUP BY 1
 ORDER BY 2 DESC;

-- 5h-2. Que indicativos salen, y si el reparto es creible. Bogota (601) y
-- Antioquia (604) deberian llevarse el grueso; un indicativo raro con muchas
-- filas es senal de que la via 1 esta leyendo basura y no un codigo de area.
SELECT LEFT(dato, 3)        AS indicativo,
       COUNT(*)             AS filas,
       COUNT(DISTINCT dato) AS numeros_distintos
  FROM bdm_datos.mat_info_ubicacion
 WHERE clase = 'TEL'
   AND dato ~ '^[0-9]+$'
   AND LEN(dato) = 10
   AND LEFT(dato, 2) = '60'
 GROUP BY 1
 ORDER BY 2 DESC;

-- 5h-3. El plan B solo sirve donde haya departamento. De lo que la via 1 NO
-- resuelve, cuanto trae departamento con el que mapear.
-- OJO: si 'sin_departamento' se lleva el grueso, el plan B tampoco cubre y
-- la columna se queda en NULL por diseno, como zona antes del 2026-12-13.
SELECT COUNT(*)                                                        AS no_derivables,
       SUM(CASE WHEN NULLIF(TRIM(departamento), '') IS NOT NULL
                THEN 1 ELSE 0 END)                                     AS con_departamento,
       SUM(CASE WHEN NULLIF(TRIM(departamento), '') IS NULL
                THEN 1 ELSE 0 END)                                     AS sin_departamento,
       COUNT(DISTINCT NULLIF(TRIM(departamento), ''))                  AS departamentos_distintos
  FROM bdm_datos.mat_info_ubicacion
 WHERE clase = 'TEL'
   AND NOT (dato ~ '^[0-9]+$' AND LEN(dato) = 10 AND LEFT(dato, 2) = '60');

-- ============================================================
-- 5h-4. EL MAPA departamento -> indicativo SE DERIVA DEL DATO (2026-12-13)
--
-- Medido con 5h-1 y 5h-3: la via 1 (el 60X dentro del numero) cubre solo
-- 3.399 de 20.522 (16,6%); el 79,7% son numeros de 7 digitos, el formato
-- anterior al cambio de 2022. De los 17.123 que la via 1 no resuelve,
-- 16.858 (98,5%) SI traen departamento, con 26 departamentos distintos.
--
-- O SEA QUE EL PLAN B HACE EL 82% DEL TRABAJO, no el resto: lo contrario de
-- lo que se recomendo primero, y queda corregido.
--
-- Y EL MAPA NO HAY QUE PEDIRSELO A LA CRC NI ESCRIBIRLO DE MEMORIA: los
-- 3.399 derivables traen el indicativo DENTRO del numero Y el departamento
-- en la misma fila. Agrupando por los dos, el mapa sale MEDIDO del dato de
-- DEV. Un mapa escrito de memoria seria una divergencia disfrazada de
-- columna poblada, como F3-09; este no lo es.
--
-- COMO SE LEE: si cada departamento apunta a UN solo indicativo, el mapa
-- esta construido y es aplicable a los 16.858. Un departamento con DOS
-- indicativos es ambiguo y se deja en NULL -- nunca se elige uno.
-- Solo lectura.
-- ============================================================

-- 5h-4a. El mapa, derivado. 'indicativos_distintos' = 1 es la condicion.
SELECT NULLIF(TRIM(departamento), '')                  AS departamento,
       COUNT(DISTINCT LEFT(dato, 3))                   AS indicativos_distintos,
       MIN(LEFT(dato, 3))                              AS indicativo_min,
       MAX(LEFT(dato, 3))                              AS indicativo_max,
       COUNT(*)                                        AS filas_que_lo_prueban
  FROM bdm_datos.mat_info_ubicacion
 WHERE clase = 'TEL'
   AND dato ~ '^[0-9]+$'
   AND LEN(dato) = 10
   AND LEFT(dato, 2) = '60'
   AND NULLIF(TRIM(departamento), '') IS NOT NULL
 GROUP BY 1
 ORDER BY 5 DESC;

-- 5h-4b. La COBERTURA del mapa derivado sobre lo que hay que poblar: de los
-- 26 departamentos de 5h-3, cuantos quedan cubiertos por 5h-4a y cuantos no.
-- Lo que no quede cubierto se queda en NULL, no se inventa.
WITH mapa AS (
  SELECT NULLIF(TRIM(departamento), '') AS depto,
         MIN(LEFT(dato, 3))             AS indicativo
    FROM bdm_datos.mat_info_ubicacion
   WHERE clase = 'TEL'
     AND dato ~ '^[0-9]+$'
     AND LEN(dato) = 10
     AND LEFT(dato, 2) = '60'
     AND NULLIF(TRIM(departamento), '') IS NOT NULL
   GROUP BY 1
  HAVING COUNT(DISTINCT LEFT(dato, 3)) = 1
),
pendientes AS (
  SELECT NULLIF(TRIM(departamento), '') AS depto, COUNT(*) AS filas
    FROM bdm_datos.mat_info_ubicacion
   WHERE clase = 'TEL'
     AND NOT (dato ~ '^[0-9]+$' AND LEN(dato) = 10 AND LEFT(dato, 2) = '60')
     AND NULLIF(TRIM(departamento), '') IS NOT NULL
   GROUP BY 1
)
SELECT CASE WHEN m.indicativo IS NOT NULL THEN 'CUBIERTO: ' || m.indicativo
            ELSE 'SIN MAPA -> se queda en NULL' END    AS estado,
       COUNT(*)                                        AS departamentos,
       SUM(p.filas)                                    AS filas_que_cubre
  FROM pendientes p
  LEFT JOIN mapa m ON m.depto = p.depto
 GROUP BY 1
 ORDER BY 3 DESC;
