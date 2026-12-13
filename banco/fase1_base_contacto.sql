-- ============================================================
-- banco/fase1_base_contacto.sql  --  COMPENSACION DEL MOTOR, NO UN PARCHE AL REPO
--
-- Fase 1 (incidente de PDN, query 2847210): las tres vistas hermanas de
-- 02_vistas_insumo_edf_views.sql leen bdm_tempo.stg_base_contacto, que en el
-- paquete NO esta declarada: la construye por CTAS
-- bdm_datos.sp_preparar_base_contacto_edf, que vive en pgm y se despliega
-- DESPUES de strct. Se dejo fuera del DDL a proposito, para no cruzar el tope
-- de 1.200 celdas del renderizador del snapshot (strct va por 1.157 y estas
-- 30 + 30 columnas lo pondrian en ~1.217, en rojo).
--
-- CUARTA FORMA EN QUE POSTGRES ES MAS ESTRICTO QUE REDSHIFT, y es nueva:
-- en Redshift las vistas van WITH NO SCHEMA BINDING, de modo que se CREAN sin
-- resolver sus referencias y el error -- si lo hubiera -- saldria al
-- consultarlas. Postgres no tiene esa clausula: el banco la transpila fuera y
-- entonces valida la referencia en el propio CREATE VIEW, con lo que
-- 02_vistas_insumo_edf_views.sql muere con
--     relation "bdm_tempo.stg_base_contacto" does not exist
-- en un despliegue que en Redshift pasa sin una queja. Las otras tres formas
-- estan en banco/README.md y la de los identificadores de 63 bytes en
-- CLAUDE.md.
--
-- Por eso el banco crea las dos tablas VACIAS antes de la fase strct. No
-- cambia lo que la bateria mide: el SP les hace DROP + CREATE al abrir cada
-- corrida, asi que para cuando algo las lee el contenido es el de verdad.
--
-- GENERADO, NO ESCRITO A MANO: las 30 columnas de cada una salen de
-- information_schema sobre las vistas v_xpm_contacto_direccion y
-- v_mock_contacto_direccion ya creadas en el banco, que es su contrato real.
-- Un inventario escrito a mano no mide el paquete -- la leccion de
-- 99_validacion_inventario.sql --, y una columna de menos aqui reproduce
-- exactamente el defecto de las 28 contra 29 del espejo mock.
-- Si el contrato de esas vistas cambia, este archivo se REGENERA.
-- ============================================================

-- bdm_tempo lo crea 00_prerequisitos_schemas.sql en la fase strct, que corre
-- DESPUES de init. Esta guarda es la misma que usa el paquete y no cambia nada
-- cuando el esquema ya esta.
CREATE SCHEMA IF NOT EXISTS bdm_tempo;

DROP TABLE IF EXISTS bdm_tempo.stg_base_contacto;
CREATE TABLE bdm_tempo.stg_base_contacto (
  pin                              VARCHAR(4000),
  relationalizelastupdate          BIGINT,
  cod_dw_ubic                      BIGINT,
  cod_dw_persona_ubic              BIGINT,
  cod_dw_direccion_fisica          BIGINT,
  id_buro_persona                  BIGINT,
  cod_pin_persona                  BIGINT,
  cod_dw_tipo_ubicacion_dir        INTEGER,
  texto_ubicacion                  VARCHAR(65535),
  texto_ubicacion_normalizado      VARCHAR(65535),
  texto_ubicacion_original         VARCHAR(65535),
  score_estandarizacion            DECIMAL(18,6),
  descripcion_gestion_registro     VARCHAR(20),
  cod_dw_ciudad                    INTEGER,
  departamento                     VARCHAR(65535),
  municipio                        VARCHAR(65535),
  tipo_ubicacion                   VARCHAR(4000),
  complemento                      VARCHAR(65535),
  tipo_via_principal               VARCHAR(4000),
  via_principal                    VARCHAR(4000),
  via_generadora                   VARCHAR(4000),
  numero_puerta                    VARCHAR(4000),
  fecha_relacion_persona_ubicaci   DATE,
  fecha_primera_relacion           DATE,
  latitud                          DECIMAL(10,6),
  longitud                         DECIMAL(10,6),
  cod_tipo_ident_fte               VARCHAR(20),
  lote                             INTEGER,
  ind_unificacion                  INTEGER,
  bloqueado                        INTEGER,
  -- 2026-12-13 (SLCOPRBA-1449): barrio, codigo postal y estrato, que la vista
  -- real toma del datashare con guarda de forma. Van aqui por lo mismo que
  -- las otras 30: el CTAS del SP hace SELECT * de la vista y en Redshift las
  -- trae solas, pero Postgres valida la referencia al CREATE VIEW.
  barrio                           VARCHAR(100),
  codigo_postal                    VARCHAR(20),
  localidad                        VARCHAR(100),
  estrato                          VARCHAR(10)
);

DROP TABLE IF EXISTS bdm_tempo.stg_mock_base_contacto;
CREATE TABLE bdm_tempo.stg_mock_base_contacto (
  pin                              VARCHAR(50),
  relationalizelastupdate          BIGINT,
  cod_dw_ubic                      BIGINT,
  cod_dw_persona_ubic              BIGINT,
  cod_dw_direccion_fisica          BIGINT,
  id_buro_persona                  BIGINT,
  cod_pin_persona                  BIGINT,
  cod_dw_tipo_ubicacion_dir        INTEGER,
  texto_ubicacion                  VARCHAR(500),
  texto_ubicacion_normalizado      VARCHAR(500),
  texto_ubicacion_original         VARCHAR(500),
  score_estandarizacion            DECIMAL(5,4),
  descripcion_gestion_registro     VARCHAR(20),
  cod_dw_ciudad                    INTEGER,
  departamento                     VARCHAR(100),
  municipio                        VARCHAR(100),
  tipo_ubicacion                   VARCHAR(50),
  complemento                      VARCHAR(200),
  tipo_via_principal               VARCHAR(50),
  via_principal                    VARCHAR(100),
  via_generadora                   VARCHAR(100),
  numero_puerta                    VARCHAR(50),
  fecha_relacion_persona_ubicaci   DATE,
  fecha_primera_relacion           DATE,
  latitud                          DECIMAL(12,8),
  longitud                         DECIMAL(12,8),
  cod_tipo_ident_fte               VARCHAR(20),
  lote                             INTEGER,
  ind_unificacion                  INTEGER,
  bloqueado                        INTEGER,
  -- 2026-12-13 (SLCOPRBA-1449): barrio, codigo postal y estrato, que la vista
  -- real toma del datashare con guarda de forma. Van aqui por lo mismo que
  -- las otras 30: el CTAS del SP hace SELECT * de la vista y en Redshift las
  -- trae solas, pero Postgres valida la referencia al CREATE VIEW.
  barrio                           VARCHAR(100),
  codigo_postal                    VARCHAR(20),
  localidad                        VARCHAR(100),
  estrato                          VARCHAR(10)
);
