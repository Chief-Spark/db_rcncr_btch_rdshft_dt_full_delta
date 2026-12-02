-- ============================================================
-- reset_mock.sql
-- SLCOPRBA-1356 (Fase 5): deja el mock en estado virgen para poder repetir la
-- bateria desde cero.
-- SLCOPRBA-1399: el bloque de Novedades del final, que falto hasta el #412.
--
-- Borra SALIDAS y CONTROL, no las tablas de insumo. Las de insumo las re-siembran
-- seed_mock_matriz.sql y seed_mock_matriz_r2.sql, que ya hacen su propio DELETE
-- idempotente por rango de ARQ -- y ese rango cubre tambien las direcciones que
-- agrega el paso de mutacion, asi que la mutacion se limpia sola al re-sembrar.
--
-- IMPORTANTE: se borran unif_control_mock Y nov_control_mock. Ahi vive el
-- Watermark, y los dos ciclos lo leen con MAX(watermark_nuevo) de las corridas
-- 'completado' (16_sp_unificacion_ciclo.sql:162, sp_novedades_ciclo_edf.sql:57).
-- Sin borrarlo, la primera corrida de la bateria heredaria el Watermark de la
-- anterior y un 'FULL' no partiria de cero. Con la tabla vacia el ciclo detecta
-- Bootstrap y fuerza FULL, que es lo que queremos.
--
-- ESO ES EXACTAMENTE LO QUE TUMBO EL JOB DEV/DATABASE #412, y conviene saberlo
-- antes de anadir aqui la siguiente tabla de control. El pipeline corre DPLY
-- DOS VECES; este archivo es el numero 1 de deploy.par, de modo que todo lo que
-- NO esta en esta lista sobrevive de una pasada a la otra. Novedades no estaba:
-- su FULL de la segunda pasada salio con bootstrap=f, los DELTA siguientes
-- leyeron el watermark 2026-06-15 que habia dejado la primera, la ventana por
-- fecha se quedo vacia y NOV-UB-12 lo cazo. La regla que queda: LO QUE UNA
-- CORRIDA ESCRIBE, EL RESET LO BORRA, y una tabla de control nueva entra aqui
-- en el mismo commit que su DDL.
--
-- NO toca bdm_stage.nomenclatura ni bdm_stage.tipo_ubicacion_dir: son catalogos,
-- los siembra el DDL y no son estado de corrida.
--
-- UTF-8 sin BOM.
-- ============================================================

-- Salidas de Unificacion
TRUNCATE TABLE bdm_datos.unificacion_direccion_mock;
TRUNCATE TABLE bdm_datos.rpu_generada_mock;
TRUNCATE TABLE bdm_datos.direccion_fisica_generada_mock;

-- El diccionario lo reconstruye el SP en cada corrida; se vacia para que un
-- fallo a mitad de camino no deje filas de una corrida anterior.
TRUNCATE TABLE bdm_stage.diccionario_complementos;
-- SLCOPRBA-1355: el Diccionario de Via, por la misma razon. Lo
-- reconstruye sp_unificacion_mock_r3_esc1 en cada Regla 3, de modo que
-- vaciarlo aqui solo evita que un residuo de otra bateria se cuele en el
-- desempate del subcaso de las dos coordenadas.
TRUNCATE TABLE bdm_stage.diccionario_via;

-- Control y traza de Unificacion (aqui vive el Watermark)
TRUNCATE TABLE bdm_datos.unif_control_etapa_mock;
TRUNCATE TABLE bdm_datos.unif_control_mock;
TRUNCATE TABLE bdm_datos.unif_escenario_censo_mock;
TRUNCATE TABLE bdm_datos.unif_alcance_censo_mock;

-- Ciclo GEO mock
TRUNCATE TABLE bdm_datos.geo_atributos_mock;
TRUNCATE TABLE bdm_datos.geo_lote_control_mock;
-- 2026-10-20: el archivo de vuelta del simulador de ArcGIS. Lo escribe
-- sp_geo_simular_arcgis_mock y sobrevivia al segundo DPLY: la busqueda de
-- resultados del ciclo (sp_rcn_geo_02_buscar_resultados_mock) lo encontraria
-- en el e2e de la segunda pasada y moveria el Lote a 'cargado' (CA-01).
TRUNCATE TABLE bdm_stage.mock_geo_respuesta;

-- Evidencia de gates
TRUNCATE TABLE bdm_stage.mock_unif_ca_result;
TRUNCATE TABLE bdm_stage.mock_unif_convergencia;

-- Salidas de Ordenamiento mock
TRUNCATE TABLE bdm_stage.mock_ord_prioridad;
TRUNCATE TABLE bdm_stage.mock_ord_control_etapa;
TRUNCATE TABLE bdm_stage.mock_ord_control;
-- SLCOPRBA-1355: el censo de alcance de la Fase 1. Entra aqui en el MISMO
-- commit que su DDL, que es la regla que dejo el job #412.
TRUNCATE TABLE bdm_stage.mock_ord_alcance_censo;
-- SLCOPRBA-1355: el hash de atributos de la Fase 3. Sin truncarlo, la segunda
-- pasada del pipeline encontraria los hash de la primera, el anti-join no
-- veria ninguna direccion como nueva y F3-05 saldria en cero. Misma regla del
-- job #412.
TRUNCATE TABLE bdm_datos.ubicacion_atributo_hash_mock;
-- SLCOPRBA-1355: el hash de atributos de cuenta, Fase 2. Mismo motivo que el
-- de ubicaciones: sin truncarlo, la segunda pasada no veria ninguna cuenta
-- como nueva y F2-07 saldria en cero.
TRUNCATE TABLE bdm_datos.cuenta_atributo_hash_mock;
TRUNCATE TABLE bdm_stage.mock_ord_ca_result;


-- ------------------------------------------------------------
-- Novedades (P0035). Ver la nota del encabezado: esta seccion falto hasta el
-- job #412 y es la unica causa de que la segunda pasada del pipeline no
-- reprodujera a la primera.
-- ------------------------------------------------------------

-- Control y traza de Novedades (aqui vive el Watermark del P0035)
TRUNCATE TABLE bdm_datos.nov_control_etapa_mock;
TRUNCATE TABLE bdm_datos.nov_control_mock;

-- Tablas finales de los dominios portados.
--   mat_info_ubicacion_mock: el cargador solo retira las llaves que VUELVEN a
--     entrar (sp_novedades_cargar_mat_ubicacion_edf.sql:29-39); lo que deja de
--     entrar se queda, y el ciclo lo cuenta en v_escritas.
--   mat_info_actividad_economica_mock: es INSERT-ONLY por diseno del legado
--     (sp_novedades_cargar_mat_acteco_edf.sql:40-46). Sin truncar, la segunda
--     pasada la duplicaria y la Severidad daria -1 en toda la etapa.
--   mat_ubicacion_agregada_mock: el cargador borra por las SIETE columnas de
--     la llave y vuelve a insertar (130.TPT:1060-1066); lo que deja de entrar
--     se queda, igual que en mat_info_ubicacion_mock.
TRUNCATE TABLE bdm_datos.mat_info_ubicacion_mock;
TRUNCATE TABLE bdm_datos.mat_info_actividad_economica_mock;
--   mat_info_contactabilidad_mock: el SP la escribe con TRUNCATE + INSERT
--     (foto completa, como el DELETE ... ALL de 111.BTQ:820), de modo que
--     se limpia sola. Entra en esta lista igual: el dia que el contrato
--     deje de ser foto completa, la segunda pasada de DPLY heredaria filas
--     y es exactamente lo que cazo NOV-UB-12 en el job #412.
TRUNCATE TABLE bdm_datos.mat_ubicacion_agregada_mock;
--   mat_info_basica_mock: igual que contactabilidad, el SP la escribe con
--     TRUNCATE + INSERT. Entra en la lista por la misma razon: lo que una
--     corrida escribe, el reset lo borra, y el dia que el contrato deje de
--     ser foto completa la segunda pasada de DPLY heredaria filas.
TRUNCATE TABLE bdm_datos.mat_info_contactabilidad_mock;
--   mat_info_punto_interes_mock, geo_distancias_mock y
--     mock_geo_distancias: el dominio d7 y su fuente. Las tres entran
--     por la regla de siempre -- lo que una corrida escribe, el reset lo
--     borra --, y las dos de GEO ademas porque el cargador de distancias
--     reemplaza POR LOTE: filas de un lote viejo sobrevivirian a la
--     segunda pasada de DPLY y d7 publicaria puntos de interes que la
--     corrida en curso no produjo.
TRUNCATE TABLE bdm_datos.mat_info_basica_mock;
--   mat_info_movilidad_mock y nov_movilidad_foto_mock: el dominio d6 y su
--     foto. LA FOTO ES LA QUE IMPORTA AQUI: es INSERT-ONLY y acumula entre
--     corridas a proposito, de modo que si el reset no la borrara, la
--     segunda pasada de DPLY compararia contra la foto de la primera y
--     emitiria eventos de movilidad que esa corrida no produjo. Es el
--     mismo mecanismo que cazo NOV-UB-12 en el job #412, y aqui tiene
--     mas filo porque la tabla esta DISENADA para acumular.
TRUNCATE TABLE bdm_datos.mat_info_punto_interes_mock;
TRUNCATE TABLE bdm_datos.mat_info_movilidad_mock;
TRUNCATE TABLE bdm_datos.nov_movilidad_foto_mock;
TRUNCATE TABLE bdm_datos.geo_distancias_mock;
TRUNCATE TABLE bdm_stage.mock_geo_distancias;

-- Contratos de etapa. Los SP los truncan al empezar, igual que el diccionario
-- de complementos; se vacian aqui por el mismo motivo que aquel: un fallo a
-- mitad de camino no debe dejar filas de otra corrida a la vista.
TRUNCATE TABLE bdm_tempo.stg_nov_ubica_etapa_9_mock;
TRUNCATE TABLE bdm_tempo.stg_nov_ubica_etapa_2_mock;
TRUNCATE TABLE bdm_tempo.stg_nov_acteco_etapa_1_mock;
TRUNCATE TABLE bdm_tempo.stg_nov_ubiagr_etapa_final_mock;

-- ------------------------------------------------------------
-- Fase 1 (incidente de PDN, query 2847210): la foto de la base del mock y sus
-- dos derivadas, mas su tabla de control. Las construye
-- bdm_datos.sp_preparar_base_contacto_mock, que llaman los orquestadores al
-- abrir la corrida, y entran aqui por la regla de siempre: lo que una corrida
-- escribe, el reset lo borra, y una tabla de control nueva entra en el mismo
-- commit que su DDL.
--
-- VAN CON DROP Y NO CON TRUNCATE, Y NO ES ESTILO. Estas cuatro no estan
-- declaradas en strct -- se quedaron fuera del paquete a proposito, para no
-- cruzar el tope de 1.200 celdas del snapshot DDL, que hoy va por 1.157 --, de
-- modo que NO EXISTEN hasta que el SP corre por primera vez. Un TRUNCATE
-- contra una tabla que no existe es un [REDSHIFT:112] y tumbaria el build en
-- cualquier ambiente limpio, que es justo donde nadie lo prueba. El SP las
-- crea con CREATE TABLE (las tres de datos) y con CREATE TABLE IF NOT EXISTS
-- (la de control), asi que dejarlas caidas es exactamente el estado de
-- partida que espera.
--
-- Y LA DE CONTROL ES LA QUE IMPORTA: es la que decide si la base se reconstruye
-- para un lote. Si sobreviviera a un reset, la segunda pasada de DPLY podria
-- reutilizar una foto tomada antes de la mutacion de la fase 3 del e2e y el
-- DELTA2 no veria el cambio. Es el modo de fallo que cazo NOV-UB-12.
-- ------------------------------------------------------------
DROP TABLE IF EXISTS bdm_tempo.stg_mock_base_contacto;
DROP TABLE IF EXISTS bdm_tempo.stg_mock_ubic_bloqueada;
DROP TABLE IF EXISTS bdm_tempo.stg_mock_reporte_conteo;
DROP TABLE IF EXISTS bdm_tempo.stg_mock_base_contacto_ctl;
DROP TABLE IF EXISTS bdm_tempo.stg_mock_unif_ubic;
DROP TABLE IF EXISTS bdm_tempo.stg_mock_unif_dirf;
DROP TABLE IF EXISTS bdm_tempo.stg_mock_regla1_driver;
DROP TABLE IF EXISTS bdm_tempo.stg_mock_regla2_driver;

-- ------------------------------------------------------------
-- Tableros de certificacion. Los dos evaluadores ya son idempotentes por
-- (lote, modo) -- el de Novedades en
-- sp_cert_evaluar_criterios_nov_mock.sql:64 --, pero la bateria debe arrancar
-- sin veredictos de corridas anteriores: un PASSED viejo junto a un lote nuevo
-- se lee mal.
-- ------------------------------------------------------------
TRUNCATE TABLE bdm_datos.cert_resultado;
TRUNCATE TABLE bdm_datos.cert_resultado_nov;
