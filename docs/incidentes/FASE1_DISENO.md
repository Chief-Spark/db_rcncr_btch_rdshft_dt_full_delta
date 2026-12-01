# Fase 1 -- Diseno. ADELANTAR el filtro de bloqueo materializando la base

**ESTADO: PROPUESTA. NO ESTA APLICADA AL PAQUETE.**

**Reemplaza la version anterior de este archivo**, que proponia optimizar el
JOIN que calcula `bloqueado` (hash de dos BIGINT) y el mapa de ciudad. Eso
abarataba el calculo **y dejaba pasar las 1.686 millones de filas enteras**:
no adelantaba el filtro y por tanto no atacaba el coste real. El mapa de ciudad
baja a Fase 2; el hash de la llave **entra aqui**, porque para filtrar temprano
hay que saber temprano quien esta bloqueado.

---

## El objetivo, en una linea

**Que al segmento pesado entren ~440 millones de filas en vez de 1.686
millones, y que la base se derive UNA vez en vez de cuatro.**

Hoy no se puede porque `bloqueado` no es una columna: es un `CASE` que depende
del `LEFT JOIN` contra `v_xpm_cuenta_bloqueada`
(`02_vistas_insumo_edf_views.sql:201-203, 235-241`). El filtro
`COALESCE(rpu.bloqueado,0) = 0` **no se puede empujar por debajo de ese join**,
asi que los 1.686 M pasan enteros y luego se tiran tres de cada cuatro.

---

## Por que TABLA y no vista

| | Vista filtrada | **Tabla materializada** |
|---|---|---|
| Volumen al segmento pesado | baja a ~440 M | baja a ~440 M |
| Re-derivaciones de la base | **siguen siendo cuatro** | **una** |
| Distribuible por `id_buro_persona` | **no** | **si** -> los joins de R1/R2 se colocan |
| Coste | ninguno | una pasada por lote + disco |

Es lo unico que mata el volumen **y** las relecturas a la vez.

---

## Las dos tablas

```sql
-- strct, nuevo. El 26% no bloqueado, estrecho y distribuido por persona.
CREATE TABLE IF NOT EXISTS bdm_tempo.stg_base_contacto (
  -- LA LISTA EXACTA DE COLUMNAS SE DERIVA DE LAS TRES VISTAS HERMANAS,
  -- NO SE INVENTA. De v_xpm_relacion_persona_ubicacion son estas once,
  -- verificadas contra el UNION ALL del archivo:
  cod_dw_persona_ubic             BIGINT,
  id_buro_persona                 BIGINT,
  cod_pin_persona                 BIGINT,
  cod_dw_ubic                     BIGINT,
  cod_dw_direccion_fisica         BIGINT,
  cod_dw_tipo_ubicacion_dir       INTEGER,
  ind_unificacion                 INTEGER,
  fecha_relacion_persona_ubicaci  DATE,
  lote                            INTEGER,
  cod_tipo_ident_fte              VARCHAR(20),
  bloqueado                       SMALLINT
  -- + las que exponen v_xpm_ubicacion_estandarizada y v_xpm_direccion_fisica
  --   (texto_ubicacion, cod_dw_ciudad, complemento, latitud, longitud,
  --    descripcion_gestion_registro, score_estandarizacion, ...).
  --   HAY QUE SACARLAS DEL ARCHIVO, UNA POR UNA, ANTES DE ESCRIBIR ESTE DDL.
)
DISTSTYLE KEY DISTKEY (id_buro_persona)
SORTKEY (id_buro_persona, cod_dw_ubic);

-- strct, nuevo. Las ubicaciones bloqueadas, solo la llave.
CREATE TABLE IF NOT EXISTS bdm_tempo.stg_ubic_bloqueada (
  cod_dw_persona_ubic BIGINT NOT NULL
)
DISTSTYLE KEY DISTKEY (cod_dw_persona_ubic)
SORTKEY (cod_dw_persona_ubic);
```

**La segunda existe para no cambiar el comportamiento de Novedades**, que es el
unico que necesita saber cuales estan bloqueadas. Son dos sitios, los dos en
`sp_novedades_ubicacion_edf.sql`:

| Linea | Que hace hoy | Que leera |
|---|---|---|
| `:137-140` | anti-join `SELECT DISTINCT ... WHERE bloqueado = 1` | `stg_ubic_bloqueada` |
| `:441-443` | `MAX(bloqueado)` por ubicacion, para `flag_op = 'E'` (`:431`) | `stg_ubic_bloqueada`, con `EXISTS` |

---

## Lo que NO cambia, y es el punto del diseno

**Las tres vistas hermanas conservan su nombre, sus columnas y su contrato**:
solo cambian el `FROM`, que pasa del datashare a `stg_base_contacto`, y
**conservan intacto el `UNION ALL`** con `rpu_generada` y
`direccion_fisica_generada`, que el motor de la R2 escribe DURANTE la corrida y
por tanto no se puede fotografiar.

```sql
CREATE OR REPLACE VIEW bdm_tempo.v_xpm_relacion_persona_ubicacion AS
SELECT ... FROM bdm_tempo.stg_base_contacto        -- antes: el datashare
UNION ALL
SELECT ... FROM bdm_datos.rpu_generada             -- IGUAL que hoy
WITH NO SCHEMA BINDING;
```

**Consecuencia: los ocho SP que las leen NO se tocan.** Ni R1, ni R2, ni R3, ni
los de Ordenamiento, ni los de Novedades salvo los dos puntos de la tabla de
arriba. Sus `AND COALESCE(rpu.bloqueado,0) = 0` se quedan donde estan y pasan a
ser no-op: **inofensivos y utiles como documentacion de la intencion.**

---

## Quien llena, cuando, y el modo de fallo que hay que evitar

**Es la parte peligrosa, no las tablas.** Si `stg_base_contacto` se queda vacia
o vieja, las vistas devuelven menos filas o filas de otra corrida **y nada
falla**. Es el patron que esta bitacora ya pago con GEO: *un fallo que no tumba
el build es peor que uno que si*.

- un SP `bdm_datos.sp_preparar_base_contacto_edf(p_lote)` reconstruye las dos
  (`TRUNCATE` + `INSERT`) y registra el lote en una tabla de control minima;
- **lo llaman los TRES orquestadores al abrir** -- `sp_unificacion_ciclo`,
  `sp_ordenamiento_ciclo`, `sp_novedades_ciclo_edf` -- y **no hace nada si ya
  se construyo para ese lote**, de modo que un Ordenamiento suelto no lee una
  foto ajena;
- **levanta excepcion si la tabla queda en cero filas.** Mejor tumbar el build
  que producir una cadena entera sobre un universo vacio;
- la tabla de control nueva y las dos `stg_` entran en `reset_mock.sql` **y** en
  el reset en linea de `run_reconocer_e2e_mock_full_delta.sql`, **en el mismo
  commit que su DDL**. El `diff` de los `TRUNCATE` de los dos archivos tiene que
  seguir saliendo vacio.

**Y el hash de la llave de cuenta bloqueada entra aqui, no en Fase 2**, porque
el `INSERT` que llena las dos tablas es justo quien paga hoy las tres
difusiones de 8 GB del `volt_tt` de 126.857.990 filas: se calcula una vez, con
`ba_id` como columna aparte -- **nunca dentro del hash**, porque `FNV_HASH` es
de 64 bits y sobre 127 M llaves la probabilidad de que exista alguna colision
es del orden del 0,04%; con `ba_id` fuera, la colision solo puede darse dentro
de la misma persona.

---

## Archivos

| Repo | Archivo | Clave |
|---|---|---|
| strct | `02_vistas_insumo_edf_views.sql` (las dos tablas + las tres vistas) | 1449 |
| strct | `02b_vistas_insumo_mock.sql` -- **paridad, el espejo queda identico modulo fuentes** | 1449 |
| pgm | `sp_preparar_base_contacto_edf.sql` + `_mock` | 1450 |
| pgm | `sp_novedades_ubicacion_edf.sql` + `_mock` (los dos puntos de `bloqueado`) | 1450 |
| pgm | los tres orquestadores: una linea de `CALL` al abrir | 1450 |
| dt | `reset_mock.sql` + el reset en linea del e2e | 1451 |

---

## Como se prueba, y que parte no se puede probar

**Certificable en DEV y QA, sin volumen, porque es igualdad de salida:**

1. **Las tres vistas, fila a fila, antes contra despues.** `FULL OUTER JOIN`
   por `cod_dw_persona_ubic`: cero filas con diferencia en ninguna columna.
2. **`mat_info_ubicacion` identica**, con especial atencion a `flag_op`: es lo
   unico que toca el cambio en Novedades.
3. La bateria mock entera: Unificacion `50/50/0`, Ordenamiento `45/44/1`,
   Novedades `26/25/1`, convergencia con checksums identicos. **Radio de
   impacto cero.**
4. `./validar.sh` en los tres repos. Y `fase dt` **dos veces seguidas**, que es
   lo unico que reproduce el doble DPLY de Jenkins.

**NO certificable fuera de PDN:** el beneficio. La medida es el `EXPLAIN` del
bloque F0-3a antes y despues -- hoy **29 `DS_BCAST_INNER`** y cuatro escaneos
de `xpm_location_val_contactinformations`; despues deberian quedar **cero
escaneos del datashare** en esa sentencia y un puñado de broadcast. Es gratis y
no ejecuta nada.

---

## Riesgos abiertos, dichos antes de empezar

1. **El disco.** ~440 M filas estrechas. Hay que medir el espacio libre del
   cluster de PDN antes de escribir una linea: si no cabe, el diseno cambia.
2. **El 26% es de DEV, no de PDN.** La bitacora ya advierte que ese reparto es
   una foto y no un invariante. Si en PDN el bloqueo fuera del 20% en vez del
   74%, la tabla seria de ~1.350 M y este diseno no sirve. **Es el primer
   numero que hay que sacar.**
3. **`flag_op = 'E'` es el unico comportamiento que puede moverse.** La bitacora
   lo da por codigo muerto en el AS-IS (`Novedad.sql:7590-7594` contra `:8393`)
   y `NOV-UB-13`/`NOV-UB-15` ya exigen cero bajas, pero **eso se verifica con la
   prueba 2, no se asume**.
4. **El coste de llenar.** Una pasada sobre 3.587 M contactos y 1.053 M cuentas
   por lote. Se paga una vez contra las 65 referencias de hoy, pero **no es
   gratis y hay que cronometrarla**.
