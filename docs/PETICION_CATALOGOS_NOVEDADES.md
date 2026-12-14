# Petición de catálogos y columnas para Novedades — dominios Ubicación, Actividad Económica y Ubicación Agregada

**SLCOPRBA-1355.** Qué falta para que `MAT_INFO_UBICACION` salga completa, por
qué falta, y qué columna concreta desbloquea cada cosa.

> **CORRECCIÓN 2026-10-20.** Escrito sin el legado de Novedades ni el catálogo
> real de `edf_views`. Con los dos en el repo (`docs/legado_teradata/`,
> `docs/edf_views/`), cambian cinco cosas:
> 1. **`V_Geografia` no "corta en Santander".** El archivo no está ordenado (trae
>    11 departamentos) y su grano es **centro poblado** (~7.978 códigos), no
>    municipio. El sustituto es `Dane Divipola Villages Codes (NH).csv`.
> 2. **`INDICATIVO` sale de `V_TELEFONO_FIJO.COD_AREA`** (`Novedad.sql:7966`), no
>    de `V_Geografia`.
> 3. **El universo de Actividad Económica** es `TMP_INBAS_ETAPA_10` cruzado con
>    `VU_PERSONA_ACTIVIDAD_ECONOMICA` (`:1288-1291`): **todas** las actividades,
>    no solo la principal.
> 4. **`Fecha_Matricula` sí está en EDF**:
>    `xpm_chamberofcommerce."…dateofmercantileregistration"`. Los CIIU
>    secundarios están en `xpm_personalinformation` y `xpm_chamberofcommerce`.
> 5. **La tabla de Actividad Económica no "sólo crece"**: `111.BTQ:823` la
>    vacía en cada corrida y el `ID` se renumera.
>
> Detalle: `docs/ANALISIS_AS_IS_HOMOLOGACION.md` y
> `docs/edf_views/RESULTADOS_CONSULTAS_EDF.md`.

El port de `PRO_Novedad_Linea_Ubicacion` está hecho y corre: produce las 42
columnas del contrato. **Cinco de ellas salen NULL** y dos CSV entregados
llegaron truncados. Nada de esto se resuelve escribiendo código.

---

## 0. LO MÁS URGENTE: `V_Hom_Tip_Ident_Linea` bloquea un dominio entero

**Ha dejado de ser "una columna sale NULL". Hoy vacía la salida completa de
Ubicación Agregada**, el tercer dominio portado.

`TIPO_IDENTIFICACION` sale NULL en toda fila porque falta este catálogo
(`sp_novedades_ubicacion_edf.sql:362`). La etapa 5 del legado une por igualdad
en esa columna (`Novedad.sql:5431`), y `NULL = NULL` es falso: el join vacía la
cadena entera. Medido en el banco con el mock: **las etapas 1 a 4 traen 8.500
filas y la 5 trae cero**, de modo que `MAT_UBICACION_AGREGADA` queda vacía.

**No es un defecto del port y no se arregla con código.** El legado no pone
centinela ahí y la etapa 2 arrastra la columna cruda (`:8624`). Meter un
`COALESCE` fundiría filas que el legado no funde: cambiaría un bloqueo visible
por un defecto silencioso.

**Lo que se pide son dos columnas y pocas filas:**

| Columna | Para qué |
|---|---|
| `Valor_Fuente` | la llave; se une contra `COD_TIPO_IDENT_FTE`, que **ya tenemos** |
| `Descripcion_Hom_Tip_Ident_Linea` | el valor publicable |

En el mock `cod_tipo_ident_fte` está poblado con dos valores distintos (`1` en
7.000 filas y `3` en 1.500), así que la llave existe; sólo falta contra qué
unirla. Con este volcado se desbloquean `NOV-UB-18`, `NOV-AE-07` y los siete
`NOV-AG-02..08`.

**Matiz para cuando se porte `Info_Basica`:** allí la llave no es la columna
pelada sino `COALESCE(COD_TIPO_IDENT_FTE_2, COD_TIPO_IDENT_FTE)` (`:3475`), y
`cod_tipo_ident_fte_2` hoy no está en nuestras vistas.

---

## 1. Los nueve catálogos que el SP consume y no se entregaron

Cruzados los catálogos que `PRO_Novedad_Linea_Ubicacion` lee
(`Novedad.sql:7303-8887`) contra los diez CSV del paquete
`novedades_mapeo_y_catalogos.zip`:

| Catálogo del legado | ¿Entregado? | Columna que bloquea | Criterio |
|---|---|---|---|
| `V_GEOGRAFIA` | sí, **truncado** | ver §3 | — |
| `V_TIPO_UBICACION_DIRECCION` | sí | — | — |
| `V_FUENTE`, `V_FUENTE_DATO` | sí | — | — |
| `V_Razon_Bloqueo` | sí | — | — |
| `V_GESTION_REGISTRO` | sí | — | — |
| **`V_Hom_TipoUbic_Dir_Linea`** | **no** | `TIPO` | `NOV-UB-16` |
| **`V_ZONA_UBICACION`** y **`V_Hom_Zona_Linea`** | **no** | `ZONA` | `NOV-UB-17` |
| ~~`V_Hom_Tip_Ident_Linea`~~ | **SÍ, llegó el 2026-10-21** | ninguna: `tipo_identificacion` **se puebla** (`sp_novedades_ubicacion_edf.sql:558-560`) | `NOV-UB-18` cerrado |
| **`V_TELEFONO_FIJO`** | **no** | `INDICATIVO` | `NOV-UB-19` |
| **`V_TIPO_CORREO`** | **no** | `TIPO_CUENTA` | `NOV-UB-20` |
| **`V_DIRECCION_ELECTRONICA`** | **no** | puente a `V_TIPO_CORREO` | `NOV-UB-20` |
| **`V_Tipo_Via`** | **no** | descripción de tipo de vía | — |
| **`V_Hom_Fuente_Linea`** | **no** | `FUENTE` de la etapa 2 | — |

**Lo que pedimos:** el volcado completo de esos nueve, en el mismo formato CSV
que los seis que sí llegaron (cabecera entrecomillada, `NULL` como texto).

**Un matiz sobre `V_Hom_Fuente_Linea`, para no pagar dos veces:** en el legado
**nunca se aplica**. `Novedad.sql:8635` escribe
`COALESCE(COALESCE(VFT.DESCRIPCION_FUENTE,'CAM'), h2.Descripcion_Hom_Fuente_Linea)`
y el `COALESCE` interno jamás devuelve NULL, así que toda fuente desconocida
sale como `'CAM'` y la homologación es código muerto. Lo hemos portado literal.
Si el catálogo llega, hay que decidir **antes** si se corrige la fórmula o se
conserva el defecto — no es una decisión de migración, es funcional.

---

## 1b. EL REPARTO POR DUEÑO, Y TRES DE LAS CUATRO NO SON UN VOLCADO (2026-12-13)

**Esta petición metía los cinco objetos en el mismo saco y eso la hacía
inejecutable: un volcado de catalogo solo desbloquea UNA de las cuatro
columnas.** El bloqueo no es el catálogo, es la **llave** con la que el legado
lo une. Leído join por join:

| Columna | Qué falta | Llave del join en el legado | ¿Basta un volcado? | **Dueño** |
|---|---|---|---|---|
| `tipo` | `V_Hom_TipoUbic_Dir_Linea` | `Descripcion_Tipo_Ubicacion_Dir`, **texto, ya lo tenemos** (`Novedad.sql:8279`) | **SÍ** | **quien entrega los CSV de catálogos** |
| ~~`zona`~~ | ~~`V_ZONA_UBICACION` + `V_Hom_Zona_Linea`~~ | ~~`cod_dw_zona_ubicacion` (`:7683`)~~ | **NO SE PIDE** | **nadie: se calcula del DANE que ya recibimos (§1e)** |
| `indicativo` | `V_TELEFONO_FIJO` | `cod_dw_telefono` (`:7968`), en **NULL** (`sp_novedades_ubicacion_edf.sql:605`) | **NO** | **EDF — datashare** |
| `tipo_cuenta` | `V_TIPO_CORREO` + `V_DIRECCION_ELECTRONICA` | `cod_dw_direccion_electronica` (`:8172`), en **NULL** (`:606`) | **NO** | **EDF — datashare** |

**Y DOS DE LOS CINCO OBJETOS NO SON CATÁLOGOS DE DOMINIO: SON RELACIONES DE
DATO.** `V_TELEFONO_FIJO` se une por `COD_DW_TELEFONO` y
`V_DIRECCION_ELECTRONICA` por `COD_DW_UBIC`: una fila por teléfono y una por
ubicación, no un dominio de códigos. **Pedirlas como volcado CSV es pedirlas al
dueño equivocado**, y además no servirían: sin `cod_dw_telefono` en nuestra RPU
no hay con qué unirlas. Las tres llaves son la `DIVERGENCIA 4` que el propio SP
ya declara (`sp_novedades_ubicacion_edf.sql:24`, `:508`).

**POR ESO LA PETICIÓN SE PARTE EN DOS, y cada mitad va a quien puede
resolverla:**

| Petición | A quién | Qué se pide exactamente |
|---|---|---|
| **A — catálogos** | el mismo que entregó `novedades_mapeo_y_catalogos.zip` | **primero: confirmar que `V_Hom_TipoUbic_Dir_Linea` y `V_ACTIVIDAD_ECONO_CIIU` EXISTEN** (los otros tres se cayeron el 2026-12-13: `V_Hom_Zona_Linea` por §1e, `V_Tipo_Via` por §1f y `V_Hom_Fuente_Linea` por ser codigo muerto en el AS-IS), en qué base y con qué columnas** (ver §1c); solo entonces el volcado CSV con el formato de los seis que sí llegaron |
| **B — datashare** | **EDF**, por la vía de `PETICION_RELACIONES_ENMASCARADAS_DATASHARE.md` | que `edf_views` publique **el código de teléfono y el de dirección electrónica** por ubicación (~~y el de zona~~: ya no hace falta, §1e), y las relaciones `V_TELEFONO_FIJO` (con su `COD_AREA`) y `V_DIRECCION_ELECTRONICA` (con su `COD_DW_TIPO_CORREO`) |

**La B es la que vale y es la que nadie había pedido.** Hasta que llegue,
`indicativo` y `tipo_cuenta` **se quedan en NULL por diseño**, no por un
catálogo pendiente, y conviene escribirlo así en el tablero. **`zona` salió de
esa lista el 2026-12-13**: ver §1e.

**Y NO HAY NADA EN CONFLUENCE: medido con cuatro CQL el 2026-12-13.** Cero
menciones de los cinco nombres en ninguna página del sitio `experian.atlassian.net`;
el único rastro es un adjunto de 2019 (`Requerimiento_NuevoReconocer_CU3.docx`,
espacio `SPEPRO`, página 345243921). Los demás aciertos son homónimos:
`TELEFONO_FIJO` como columna de un archivo plano de CIREX. **La malla de
Reconocer** (diagrama `588498940`, `SPEPRO`, 2026-11-23) solo declara jobs
`CAT_*` para `TIPO_ATRIBUTO`, `ATRIBUTO`, `GEOGRAFIA` y `CARACTERISTICAS`:
**evidencia parcial, no medición**, porque el cuerpo del diagrama llega truncado.

---

## 1c. NO TENEMOS NI UNA EVIDENCIA DE QUE ESOS NUEVE OBJETOS EXISTAN (2026-12-13)

**Y eso cambia qué se pide: no un volcado, sino una CONFIRMACIÓN.** Lo único
que sabemos de los nueve es que **una línea de `Novedad.sql` los nombra dentro
de un `LEFT JOIN`**. Medido en las cuatro fuentes que tenemos, no estimado:

| Fuente | Objetos hallados |
|---|---|
| los **21 CSV** de `docs/legado_teradata/reconocer/catalogos/` | **0 de 9** — sí está `V_Hom_Tip_Ident_Linea`, que es el que llegó el 2026-10-21 |
| `docs/edf_views/catalogos_collibra_2026-10-21.csv` (308 filas) | **0 de 9** |
| `docs/edf_views/svv_all_tables_2026-10-20.csv` (catálogo de DEV) | **0 de 9** |
| `grep` de `CREATE VIEW` en **todo** `legado_teradata/` | **0**: ningún DDL de ninguno |

**Y ni el esquema conocemos:** el legado los cualifica con `'||P_BDVISTA||'`,
que es un **parámetro** del procedimiento (`Novedad.sql:7683`, `:7968`, `:8172`,
`:8278-8279`), de modo que no podemos decir ni en qué base viven.

**Las tres consecuencias, y la tercera es la que ahorra una vuelta:**

1. **La petición A no puede redactarse como "danos el volcado"**, porque nadie
   puede volcar lo que no se ha localizado. Se pide, en este orden: **existe?
   en qué base? con qué columnas?** y solo entonces las filas.
2. **Un nombre citado en un SP no prueba que el objeto exista.** Es la hermana
   de la lección del inventario: *un inventario no es una medición*. Aquí ni
   inventario hay — hay una cita.
3. **Al menos uno de los nueve es código muerto en el AS-IS y por tanto puede no
   existir sin que nada falle: `V_Hom_Fuente_Linea`.** Su `COALESCE` interno
   nunca devuelve NULL (`Novedad.sql:8635`), así que Teradata nunca usa el
   resultado de ese join. **Si una vista inexistente estuviera referenciada, el
   SP fallaría al ejecutarse** — de modo que su ausencia del material es, con
   más probabilidad, una entrega incompleta que un objeto que no existe. **Es
   hipótesis, no dato**, y la cierra la respuesta a la pregunta 1.

---

## 1d. `V_ACTIVIDAD_ECONO_CIIU` LLEGÓ Y NO BASTA: LE FALTA LA COLUMNA QUE HACE ÚNICA LA LLAVE (2026-12-13)

**Entregado el 2026-12-13 y guardado en
`docs/legado_teradata/reconocer/catalogos/REC_VISTA - V_Actividad_Econo_CIIU.csv`.**
Tres columnas: `Cod_DW_Act_Econo_CIIU`, `Cod_Act_Econo_CIIU_Fte`,
`Desc_Act_Econo_CIIU`. **El nombre del archivo dice `ACTIVIDAD_ECONOMICA` y el
legado la llama `V_ACTIVIDAD_ECONO_CIIU`** (`Novedad.sql:1362`, `:3182`): misma
clase de cruce de nomenclatura que ya se pagó con `NOV-HIS-01`.

**MEDIDO SOBRE EL ARCHIVO, no estimado:**

| Medida | Valor |
|---|---|
| Filas | **1.971** |
| `Cod_DW_Act_Econo_CIIU` | **1.971 distintos**, cero repetidos |
| `Cod_Act_Econo_CIIU_Fte` | **916 distintos** → **843 códigos con más de una fila** |
| de esos 843 | **602** repiten la misma descripción; **241** traen descripciones **DISTINTAS** |
| longitud del `Fte` | **4 dígitos en las 1.971**, ninguno no numérico |
| el prefijo `(*)` como desempate | **no sirve: 0 de 843** — solo 61 filas lo llevan |

**POR QUÉ NO SE PUEDE CABLEAR HOY, Y NO ES UN DETALLE COSMÉTICO.** El join del
legado va por `COD_DW_ACT_ECONO_CIIU` — el surrogate del DWH —, y **nosotros
no lo tenemos**: nuestro insumo trae `cod_act_econo_ciiu_fte`
(`sp_novedades_actividad_economica_edf.sql:149`, `:157`, `:168`), que viene de
EDF. Unir por ahí **multiplicaría hasta x3** y, en los 241 grupos de descripción
distinta, **el valor de `actividad_economica` dependeria de qué fila gane**.

**Lo que falta es `VERSION_CODIFICACION_CIIU`**, y es exactamente la columna con
la que el legado desempata:
`ORDER BY CAST(VAEC.Cod_Act_Econo_CIIU_Fte AS INTEGER) DESC, VAEC.VERSION_CODIFICACION_CIIU DESC`
(`Novedad.sql:3185`, `:3198`, `:3358`, `:3368`, `:3674`). El mismo código de
fuente existe en **varias versiones de la codificación CIIU**, y sin la versión
no hay criterio para elegir la vigente.

**Y ADEMÁS ES LA COLUMNA QUE POBLARÍA `version`**, que hoy sale
`CAST(NULL AS INTEGER)` por el mismo motivo
(`sp_novedades_actividad_economica_edf.sql:151`).

**LO QUE SE PIDE, EN UNA LÍNEA:** **el reexport de la misma vista con
`VERSION_CODIFICACION_CIIU`**. Con ella, `NOV-AE-06` se cierra y las dos
columnas se pueblan. Sin ella no se cablea: un desempate inventado por nosotros
sería una divergencia disfrazada de criterio cumplido, que es lo mismo que se
decidió no hacer con `F3-09` y `F3-10`.

**La lección, y ya va dos veces en esta página: un catálogo entregado no está
entregado hasta que su LLAVE es única contra la columna que de verdad tenemos.**
Se mide con `COUNT(*)` contra `COUNT(DISTINCT llave)` sobre el propio archivo,
antes de escribir una línea de DDL.

### 1d-bis. LLEGÓ CON LA VERSIÓN (2026-12-14) Y TAMPOCO DEJA LA LLAVE ÚNICA: SE CABLEA CON DESEMPATE

John Bueno reentregó la vista con `Version_Codificacion_CIIU` (1.012 filas en
versión 4 y 959 en versión 3); el archivo de arriba ya es el nuevo. **Medido:**
aun tomando la versión más alta, **843 de 916 códigos siguen con más de una
fila** y **131** con descripción distinta. Son la misma actividad escrita dos
veces (`FARMACEUTICOS` / `FARMACIUTICOS`, `PARTES DEL CALZADO` / `PARTES DE
CALZADO`, cortes con `(**)`). La versión no basta porque el legado la usa como
desempate **después** de unir por `COD_DW_ACT_ECONO_CIIU`, que no tenemos.

**Decisión de Francisco (2026-12-14): se cablea igual, con una fila por código:
versión más alta y, si empata, `Cod_DW` mayor.** Es determinista y la
divergencia frente al legado es solo de texto. Hecho en strct
`29_ddl_catalogo_actividad_econo_ciiu.sql` (SLCOPRBA-1449) y en
`sp_novedades_actividad_economica_edf.sql` (SLCOPRBA-1450). `NOV-AE-06` deja
de estar bloqueado. Queda medir en DEV qué porcentaje de los CIIU de EDF
encuentra descripción (el SP rellena a cuatro dígitos si EDF manda menos).

---

## 1e. `zona` NO NECESITA CATÁLOGO: SE CALCULA DEL DANE (2026-12-13)

**Conclusión: `V_ZONA_UBICACION`, `V_Hom_Zona_Linea` y la llave
`cod_dw_zona_ubicacion` salen de esta petición.** No porque hayan llegado, sino
porque el valor que el negocio ve se deriva de una columna que ya recibimos.

La fuente es `Documentacion HDC + Reconocer` (Confluence, espacio `CCH`, página
603075232, 2026-12-08), que documenta campo por campo lo que el consumidor ve en
el informe de HDC Ley producto 64:

| Campo del informe | Cómo lo obtiene, según esa página |
|---|---|
| **Zona** (§3.5) | *"BDLDI3 calcula el código U/R a partir del DANE normalizado"*, y el helper cambia `U` por `URB` y `R` por `RUR`. **Ningún catálogo** |
| **Estrato** (§3.3) | *"la etapa host busca el dato en la coincidencia cartográfica"* y *"no aplica un catálogo"*. Es ArcGIS, o sea el contrato GEO de la §2 |
| Tipo (§3.4) | tres banderas booleanas — residencia, laboral, correspondencia — que componen `RES - LAB - CRR` |

**Y la llave del cálculo ya la tenemos, medido en nuestro propio código:**
`24_ddl_catalogo_divipola_cabecera.sql:13` dice *"Solo cabeceras: código de 8
dígitos terminado en 000"*, y su siembra lo confirma — `5001000` es Medellín
cabecera. La regla del host es exactamente esa: **termina en `000` → urbano, si
no → rural.**

**Pero sería una divergencia nuestra, no paridad, y hay que escribirlo así.** El
legado de Novedades no calcula nada: une por catálogo (`Novedad.sql:7671-7672`,
`:7683`), y un `grep` de `URB`/`RUR` en los 406 KB de `Novedad.sql` da **cero**.
El cálculo por DANE es de **otro componente** — el host del HDC —, igual de
legítimo para el negocio y distinto del AS-IS que portamos.

**Falta una medición antes de cablearlo, y puede tumbarlo.** `cod_dw_ciudad` es
INTEGER, así que Medellín viaja como `5001000`: se pierde el cero de cabeza y
los tres últimos dígitos no se alteran, con lo que la regla aguanta. Lo que la
rompe es un DANE de **cinco** dígitos — solo municipio, sin centro poblado —:
ahí no hay nada que leer. Hay que contar en DEV cuántos `codigo_dane` traen 7-8
dígitos y cuántos 5. **Sin ese número, cablearlo es suponer.**

## 1f. `V_Tipo_Via` TAMPOCO SE PIDE: SU COLUMNA NO LLEGA A NINGUNA MAT (2026-12-13)

**Conclusión: sale de la petición A.** No porque tengamos el dato, sino porque
el entregable no lo lleva.

`V_Tipo_Via` se une en `Novedad.sql:8280` por `Cod_DW_Tipo_Via` y sí proyecta
una columna, `h4.Descripcion_Tipo_Via` (`:8265`). Lo que no hace es llegar al
final. Medido archivo por archivo:

| Dónde | Ocurrencias de `tipo_via` |
|---|---|
| `Vstg_Reconocer_Info_Ubic_Agrupa_Delta` (`120.TPT:515-610`) | **2** — `Descripcion_Tipo_Via` y `Tipo_Via_Principal` |
| `Vstg_Reconocer_Info_Ubic_Agrupa` (`120.TPT:374-514`), **la única que carga el 130** | **0** |
| `P0035_Extractor_Novedades_130.TPT` completo | **0** |
| `111.BTQ` y `140.BTQ` | **0** |
| nuestros tres paquetes (`descripcion_tipo_via`) | **0** |

El `130.TPT:354` carga desde la vista **no**-Delta
(`SELECT * FROM Vstg_Reconocer_Info_Ubic_Agrupa WHERE Severidad <> -1`), y esa
no proyecta la columna. La `_Delta` existe para comparar contra las copias
`BK_*` y decidir qué cambió; sus columnas de vía no viajan a ninguna de las
siete `MAT_*`. **Nuestra `mat_ubicacion_agregada` no la declara, y no es un
hueco del port: es el contrato.**

**Lo que el XPM aporta aquí es secundario**, y conviene no confundir los dos
argumentos: `standardizedTipoViaPrincipal` ya trae la sigla (`KR` 1.568, `CL`
596, `DG` 46, `AV` 44, `TV` 21 sobre 2.281 ubicaciones medidas), de modo que
incluso si algún día la columna entrara al contrato, el insumo está. El motivo
para no pedirla es el de arriba.

## 1g. `tipo_cuenta` SE RETIRA DE LA PETICIÓN: DECISIÓN CERRADA (2026-12-13)

**No se le pide nada a nadie por esta columna.** Decisión del usuario:
*"edf no tiene como publicarla, supongo que debemos seguir dejando en null"*.

El legado la resuelve en **dos saltos** (`Novedad.sql:8170-8173`):

```
TMP_UBICA_ETAPA_6.COD_DW_UBIC
  └─> V_DIRECCION_ELECTRONICA  por COD_DW_UBIC        → COD_DW_TIPO_CORREO
        └─> V_TIPO_CORREO      por COD_DW_TIPO_CORREO → DESCRIPCION_TIPO_CORREO
```

**Esta petición decía que la llave era `cod_dw_direccion_electronica` y era
falso.** La llave de entrada es `COD_DW_UBIC`, que sí existe en nuestro modelo
— pero el nuestro es un **hash propio**, `FNV_HASH(texto estandarizado || '|' ||
DANE)`, y no el surrogate del DWH de Teradata. Aunque EDF publicara
`V_DIRECCION_ELECTRONICA` tal cual, sus llaves no casarían con las nuestras.
Es el mismo bloqueo que `COD_DW_ACT_ECONO_CIIU` en la sección 1d.

| Lo que se pedía | Por qué no sirve |
|---|---|
| CSV de `V_TIPO_CORREO` a catálogos | sin el primer salto no hay código que traducir |
| `V_DIRECCION_ELECTRONICA` a EDF | es relación de dato, y su `COD_DW_UBIC` es de Teradata |

**Lo único que lo desbloquearía:** que EDF publique el tipo del correo
**colgado del contacto, por `(id, index)`** — la llave que sí compartimos,
exactamente como ya hace con `contacttype`. Si alguna vez se plantea, esa es la
petición, y no un volcado.

**Y que no había sustituto está medido:** de las 1.071 columnas del catálogo de
DEV, 57 llevan `type`/`tipo` y ninguna es el tipo de un correo (las de cuenta
son financieras). El `contacttype` de las filas con `@` vale `10` en el 99,95%
—código de canal—, y `standardizedtipo` resultó ser la *forma* de la dirección
(`VIA`, `DESCRIPTIVE`, `RURAL`, `MANZANA`), otro dominio.

## 2. Las cuatro columnas del contrato GEO que no se persisten

El contrato `Salida_Georreferenciacion` entrega **32 columnas** y
`bdm_datos.geo_atributos` guarda cinco. El cargador lee las 32 al staging y
mapea sólo cinco posiciones —`sp_geo_cargar_georreferenciacion.sql:268-291`—
porque **las demás posiciones no están fijadas en ningún documento que
tengamos**. El propio código lo dice en `:443-446`:

> *"Los atributos barrio/estrato del contrato de 32 columnas son extensibles;
> no hay columna de origen fija en el staging, por lo que se dejan sin
> sobrescribir (NULL según DDL) hasta pinnar su posición en el contrato."*

| Columna de `MAT_INFO_UBICACION` | Origen en el legado | Estado | Criterio |
|---|---|---|---|
| `BARRIO` | `RELACION_UBICAC_ESTANDAR_GEO.URBANIZACION_BARRIO` | columna declarada en `geo_atributos`, **nunca escrita** | `NOV-UB-21` |
| `ESTRATO` | `V_ESTRATO_DIRECCION.DESCRIPCION_ESTRATO` | ídem | `NOV-UB-21` |
| `LOCALIDAD` | `RELACION_UBICAC_ESTANDAR_GEO.LOCALIDAD_COMUNA` | **no existe columna** | `NOV-UB-22` |
| `CODIGO_POSTAL` | `RELACION_UBICAC_ESTANDAR_GEO.COD_POSTAL` | **no existe columna** | `NOV-UB-22` |

**Lo que pedimos:** `Salida_Geo.pdf` —el contrato de las 32 columnas con su
orden— para pinar las posiciones. Con eso se amplía `geo_atributos` y las
cuatro se desbloquean de una vez.

**Lo que NO hace falta pedir:** `CODIGO_DANE`. Sale del datashare, no del
contrato GEO: es `standardizeddanecode`, que
`02_vistas_insumo_edf_views.sql:52-58` ya expone como `cod_dw_ciudad`. Lo
mismo con `CIUDAD` y `DEPARTAMENTO`, que vienen estandarizados en la misma
vista.

---

## 2b. TRES DE ESAS CUATRO COLUMNAS YA TIENEN RELLENO DESDE EL DATASHARE, Y LA PETICIÓN NO SE CAE (2026-12-13)

**Medido contra el catálogo de DEV** (`docs/edf_views/svv_all_columns_2026-10-20.csv`,
1.071 columnas), tres de las cuatro existen en `edf_views` y ya están cableadas
(strct `9acd63d`, pgm `792f0d5`):

| Columna | En EDF | Útil en DEV | Qué sigue pidiéndose a GEO |
|---|---|---|---|
| `BARRIO` | `contactinformations.val.contactneighborhood` | **60.421 (5,7%)** | el 94% restante |
| `ESTRATO` | `xpm_location."location.val.stratum"` | 711 (0,05%) | **prácticamente todo** |
| `CODIGO_POSTAL` | `contactinformations.val.contactzipcode` | **~0** | **todo**: el campo trae DANE de 5 dígitos (`25754`), no postales de 6 |
| `LOCALIDAD` | **no existe** | — | **todo** |

**Por qué la petición sigue en pie:** EDF es *relleno parcial*, el contrato GEO
es la fuente del legado (`V_ESTRATO_DIRECCION`,
`RELACION_UBICAC_ESTANDAR_GEO.URBANIZACION_BARRIO`) y es la única que cubre el
universo. Lo que cambia es la urgencia: `BARRIO` ya no sale vacío del todo, y
`CODIGO_POSTAL` y `LOCALIDAD` siguen dependiendo **solo** de GEO.

**Y una consecuencia de diseño que hay que resolver cuando GEO llegue:** aguas
abajo tiene que ir `COALESCE(geo, edf)` con GEO delante. Hoy no está puesto
porque la subconsulta `g` de `v_xpm_ubicacion_estandarizada` filtra por
coordenada no nula, y ampliar ese `WHERE` cambiaría qué fila gana su
`ROW_NUMBER`, o sea latitud y longitud, que están certificadas.

## 3. Dos CSV llegaron truncados a 1.000 filas exactas

| Archivo | Filas | Señal |
|---|---|---|
| `REC_VISTA - V_Geografia.csv` | **1.000** | corta en `68872 VILLANUEVA (SANTANDER)`, a mitad del departamento 68 en orden alfabético. Colombia tiene ~1.100 municipios |
| `BDM_VISTA - V_Cod_Entrega_Dato.csv` | **1.000** | catálogo de suscriptores con exactamente 1.000 filas es improbable |

Es la firma de un export con límite de 1.000 filas. Por eso
`21_ddl_catalogos_dominio.sql:23-25` decidió **no cargarlos**: un catálogo
geográfico a medias no da error, da *joins* que no casan, en silencio.

**Lo que pedimos:** el reexport completo de los dos.

**ENTREGADOS COMPLETOS EL 2026-12-14** (John Bueno): `V_Geografia` 8.017 filas
y `V_Cod_Entrega_Dato` 46.787, las dos con llave única. Reemplazan a los
truncados en `docs/legado_teradata/reconocer/catalogos/`. **No se cargan en
Redshift**: ningún SP portado los lee. Y el `Indicativo_Telefonico` de
`V_Geografia` es de UN dígito (formato anterior a 2022) y es el de la ciudad,
no el del teléfono: no sirve para `INDICATIVO`, por la misma razón que se
descartó el plan B del indicativo.

**Impacto hoy:** bajo para Ubicación, porque `CODIGO_DANE`, `CIUDAD` y
`DEPARTAMENTO` los resolvemos por el datashare. Alto para los dominios que
falten por portar, y para el `INDICATIVO`, que en `V_Geografia` viene como
`Indicativo_Telefonico`.

---

## 4. Resumen de lo que se pide, en orden de valor

| # | Qué | Desbloquea |
|---|---|---|
| ~~**0**~~ | ~~`V_Hom_Tip_Ident_Linea`~~ **ENTREGADO el 2026-10-21** | ya no bloquea nada: ver §1b |
| 1 | `Salida_Geo.pdf` (contrato de 32 columnas con su orden) | `BARRIO`, `ESTRATO`, `LOCALIDAD`, `CODIGO_POSTAL` — y de paso `ZONA` y `tipo_via`, que también viajan en ese contrato |
| 2 | `V_Hom_TipoUbic_Dir_Linea` — **petición A de §1b** | `TIPO`. **`ZONA` ya no se pide** (§1e: se calcula del DANE) y **`V_Tipo_Via` tampoco** (§1f: su columna no llega a ninguna MAT) |
| 3 | **petición B de §1b, a EDF**: el indicativo del teléfono fijo y el tipo de correo, por ubicación. ~~`V_ZONA_UBICACION`~~ salió el 2026-12-13 | `INDICATIVO` y `TIPO_CUENTA` |
| ~~4~~ | ~~Reexport completo de `V_Geografia` y `V_Cod_Entrega_Dato`~~ **ENTREGADOS el 2026-12-14** | los dominios que faltan por portar |
| ~~5~~ | ~~`V_ACTIVIDAD_ECONO_CIIU`~~ **ENTREGADO con versión el 2026-12-14 y cableado** (§1d-bis) | `ACTIVIDAD_ECONOMICA` y `VERSION` de `MAT_INFO_ACTIVIDAD_ECONOMICA` |

---

## 5. Decisiones funcionales que no son una petición de datos

**(a) CERRADA — las cinco columnas en blanco y el `'CAM'` de la fuente se
reproducen tal cual.** Decisión del equipo, SLCOPRBA-1355.

`REPORTADO_DESDE`, `ULTIMO_REPORTE`, `FUENTE`, `NUMERO_REPORTES` y
`NUMERO_ENTIDADES` llegan a `MAT_INFO_UBICACION` como NULL y 0 **literales**
(`Novedad.sql:8358-8363`); sus valores reales viven en `TMP_UBICA_ETAPA_2`,
que esa ruta no consume. Y la homologación de fuente nunca se aplica, porque
el `COALESCE` interno de `:8635` jamás devuelve NULL: todo sale `'CAM'`.

**No se pueblan y no se corrige.** El criterio es reproducir el legado, y esto
deja de ser una divergencia abierta: es el comportamiento esperado. El
criterio `NOV-UB-09` del tablero verifica justamente que **sigan** en blanco.
Si alguien los ve vacíos en el entregable, esto es la razón.

**(b) CERRADA — la baja por bloqueo no existe en el AS-IS, y no la inventamos.**

`FLAG_OP = 'E'` **es código muerto en el legado**, y con él la única vía de
borrado de `MAT_INFO_UBICACION`. La etapa 1 hace el anti-join contra
`V_BLOQUEO` (`Novedad.sql:7590-7594`: `LEFT JOIN … WHERE BLQ.COD_DW_PERSONA_UBIC
IS NULL`) y la etapa 9 vuelve a unir **esa misma tabla por esa misma llave**
para preguntar `BLQ.FECHA_BLOQUEO = DATE - 1` (`:8393`, `:8416`). Lo que
sobrevivió a la etapa 1 no está en `V_BLOQUEO`, así que la comparación nunca
da TRUE.

Arrastra al TPT: `Severidad = 2` —el borrado— sale únicamente de
`WHEN STG.FLAG_OP = 'E' THEN 2` (`120.TPT:163`). **Sin `'E'` no hay Severidad 2
y el UPSERT de `130.TPT` nunca borra una fila: el AS-IS sólo inserta y
actualiza.**

Lo reproducimos tal cual, igual que las otras trampas, y los criterios
`NOV-UB-13` y `NOV-UB-15` verifican que **sigamos sin emitir bajas**. Si el
TO-BE quiere que una ubicación bloqueada se dé de baja de verdad, eso es un
cambio funcional y hay que pedirlo: no es un defecto de la migración.

**(c) El control de lote del legado no funciona.** `LOG_TD` se borra al inicio
de cada corrida (`P0035_Extractor_Novedades_111.BTQ:64-65`) y el watermark que
los SP leen es `MAX(FECHA_HORA_FIN)` de esa misma tabla
(`Novedad.sql:242-247`): siempre NULL, así que **toda corrida del AS-IS es
FULL** y la lógica DELTA es código latente nunca ejercitado. Además
`_140.BTQ` declara `FncUpdate_LogTD` (`:47-61`) y no la llama (`:853-858`).
Hemos construido el control desde cero sobre el patrón `unif_control`, que sí
está certificado. **Hay que confirmar que el TO-BE quiere delta de verdad**, y
no la recarga completa que el AS-IS hace en la práctica.

---

## 6. Dominio ACTIVIDAD ECONÓMICA: un catálogo más, y dos columnas en blanco

El segundo dominio ya está portado
(`sp_novedades_actividad_economica_edf.sql`, del legado
`PRO_Novedad_Linea_Historial`, `Novedad.sql:1060-1420`) y corre en Redshift
real. Produce las ocho columnas del contrato y **dos salen NULL por el mismo
motivo que las de Ubicación: falta el catálogo.**

| Catálogo del legado | ¿Entregado? | Columna que bloquea | Cita |
|---|---|---|---|
| **`V_ACTIVIDAD_ECONO_CIIU`** | **no** | `ACTIVIDAD_ECONOMICA` y `VERSION` | `Novedad.sql:1352-1354` |
| `V_Hom_Tip_Ident_Linea` | **no** (ya pedido en §1) | `TIPO_IDENTIFICACION` | — |

**`V_ACTIVIDAD_ECONO_CIIU` no estaba en esta petición y es un olvido nuestro:**
no aparece en los diez CSV de `novedades_mapeo_y_catalogos.zip` y tampoco se
había pedido. Se pide ahora, en el mismo formato que el resto.

**Lo que NO se pide, para no confundir una divergencia con un dato que falta:**

- **`V_PERSONA_ACT_ECONOMICA_CIIU`.** El legado arma su universo de ahí y trae
  `COD_DW_ACT_ECONO_CIIU`, `FECHA_REPORTE` e `INFO_BASICA_ID` por fila.
  Nosotros lo sacamos de `v_xpm_ciiu_persona`, que son **dos** columnas
  (`02_vistas_insumo_edf_views.sql:364-370`), y el CIIU viene directo del
  datashare en `bestpersonalinformation.mainisiccodeforproduct`. Funciona; no
  hay nada que pedir.
- **`V_Persona_Juridica_Camara`.** El legado hace
  `COALESCE(VPAE.FECHA_REPORTE, VPJC.Fecha_Matricula)` (`:1355`). Esa vista no
  está en el datashare y la rama de `Fecha_Matricula` no se porta. **Es una
  divergencia de grano, no un catálogo:** nuestro único fechado es `cutoffdate`,
  que vive por ubicación, así que agregamos con `MAX` por persona. Lo que
  escribimos es *"la fecha más reciente en que se vio a la persona"*, no la del
  reporte de su CIIU. Si el TO-BE necesita el grano fino, hay que pedir la
  vista; si no, esto es lo que hay y queda documentado.

**(d) ~~ABIERTA — la tabla final sólo crece, y es del legado.~~ CERRADA 2026-10-20: falso. `111.BTQ:823` vacía la tabla antes de cada carga; lo que sigue describe el UPSERT sobre una tabla ya vacía.** El UPSERT de
`130.TPT` no actualiza nunca en este dominio: el `ID` se asigna como
`MAX(ID) + SUM(1) OVER (ROWS UNBOUNDED PRECEDING)` sobre la tabla viva
(`120.TPT:177`), de modo que cada fila preparada estrena un `ID` por encima del
máximo y el `UPDATE … WHERE ID = :IN_ID` (`:722`) no encuentra nada; el
`INSERT FOR MISSING UPDATE ROWS` (`:750`) inserta siempre. Y el `DELETE` de
`:753` es código muerto, porque ninguna rama de su Severidad devuelve 2
(`120.TPT:186-197`) — el mismo patrón que el `FLAG_OP = 'E'` de §5(b).

**Hoy no se nota** porque `ACTIVIDAD_ECONOMICA` y `VERSION` salen NULL y la
comparación de Severidad da falso. **El día que llegue
`V_ACTIVIDAD_ECONO_CIIU`, una persona cuyo CIIU cambie de descripción acumulará
una fila nueva en cada corrida.** Lo reproducimos literal, como el resto, pero
esta es la decisión funcional que hay que tomar **antes** de entregar el
catálogo, no después.


---

## Petición: `V_CONTACTABILIDAD` (bloquea la tabla dominio d5)

*Añadida el 2026-10-21. Redactada para poder enviarse tal cual.*

### El texto a enviar

> **Asunto: equivalente en EDF de `REC_VISTA.V_CONTACTABILIDAD`**
>
> Estamos migrando Reconocer de Teradata a Redshift. Nos falta una sola fuente para poder construir **`MAT_INFO_CONTACTABILIDAD`**, que es una de las siete tablas dominio que consume el producto Batch.
>
> En Teradata esa tabla se construye en `PRO_Novedad_Linea_Contact` y **toda su información sale de `REC_VISTA.V_CONTACTABILIDAD`**, con llave `COD_DW_CONTACTABILIDAD` (`Novedad.sql:287, :357, :432, :570, :614`). Su contrato son estas **12 columnas** (`P0035_Extractor_Novedades_120.TPT:266-305`):
>
> | Columna | | Columna |
> |---|---|---|
> | `ID` | | `SECTOR` |
> | `CONTACTABILIDAD` | | `UBICACION_ID` |
> | `FECHA_ULTIMO_CONTACTO` | | `PESO` |
> | `FECHA_GESTION` | | `MEJOR_RESULTADO_3MESES` |
> | `MEJOR_DIA_GESTION` | | `MEJOR_RESULTADO_6MESES` |
> | `MEJOR_HORA_GESTION` | | `REPORTADO_POR` |
>
> La llave de la tabla final es **`(ID, SECTOR, UBICACION_ID)`**.
>
> **`V_CONTACTABILIDAD` no es un catálogo: es un log de eventos de gestión**, una fila por intento de contacto (`COD_DW_CONTACTABILIDAD`). De ella leemos ocho columnas: `COD_DW_CONTACTABILIDAD`, `COD_DW_PERSONA_UBIC`, `FECHA_GESTION`, `TIPO_UBICACION`, `INDICADOR_EFECTIVIDAD`, `GESTION`, `COD_DW_TIPO_ENVIO_CONTACTO` e `ID_BURO_SUSCRIPTOR`.
>
> **Y con la vista sola no basta**: el mismo SP cruza cinco objetos más, y sin ellos las columnas calculadas salen nulas. Los pedimos en el mismo paquete:
>
> | Objeto | Para qué | Cita |
> |---|---|---|
> | `V_CONTACTO_EFECTIVO` | decide si un intento cuenta como contacto efectivo: cruza `DESCRIPCION_TIPO_UBICACION` + `INDICADOR_REAL_EFECTIVIDAD`. **Es un `INNER JOIN`**: sin él no sale ni una fila | `Novedad.sql:360-361, :431-432, :617` |
> | `V_PRIORIDAD_GESTION_DIR` | `ORDEN_PRIORIDAD_GESTION` por código de gestión, canal dirección | `:362` |
> | `V_PRIORIDAD_GESTION_EMAIL` | lo mismo, canal correo | `:363` |
> | `V_PRIORIDAD_GESTION_TEL` | lo mismo, canal teléfono | `:364` |
> | `V_PRIORIDAD_GESTION_CEL` | lo mismo, canal celular | `:365` |
>
> (El sexto, `TMP_NCONTACT_AGR_SECTOR`, es una temporal del propio proceso y la construimos nosotros.)
>
> **Ya verificamos que no está en el datashare.** Buscamos en `svv_all_columns` de `ds_dba_rncr_batch.edf_views` por `contact`, `gestion`, `effect`, `result`, `call` y `attempt`, y ninguna columna corresponde a estos datos de gestión.
>
> **Nos sirve cualquiera de estas tres respuestas:**
>
> 1. **Existe en EDF con otro nombre** → díganos cuál y publicamos la vista contra él.
> 2. **No está en EDF porque vive en otro sistema** → díganos cuál y cómo se accede.
> 3. **No se va a migrar** → nos sirve igual, pero necesitamos que quede dicho: en ese caso la tabla dominio `MAT_INFO_CONTACTABILIDAD` **no se entrega** y el Batch tendrá que contar con seis.
>
> **El mismo objeto desbloquea otra cosa**, por si ayuda a priorizar: el Ordenamiento usa la contactabilidad para dos reglas que hoy no podemos portar — la sobrescritura a prioridad `999999` de un celular verificado (`Caracteristicas.txt` CR2907) y el filtro `CO01TEL022_cat > 0` del ranking de teléfonos (`:1213`). Una respuesta cierra las tres cosas.

### Por qué está redactada así

- **Nombra el objeto y la llave**, no "los datos de contactabilidad". Una pregunta vaga vuelve con una respuesta vaga.
- **Lista las 12 columnas**: permite que el del otro lado busque por contenido y no por nombre.
- **Dice lo que ya verificamos**, para que no nos devuelvan "búsquenlo en el datashare".
- **Ofrece el "no se va a migrar" como respuesta válida.** Es la que más probablemente es cierta, y si no se ofrece explícitamente nadie la da: se queda el hilo abierto para siempre. Y para nosotros cierra el alcance, que es lo que necesitamos.

### Búsqueda previa en la documentación de Experian (Confluence, 2026-10-21)

**Resultado: en la documentación de EDF/XPM no existe nada equivalente a
`V_CONTACTABILIDAD`.** Eso no cierra la petición — la decide el equipo de EDF,
no un buscador — pero sí permite enviarla diciendo que ya buscamos, y hace que
la respuesta (3) "no se va a migrar" sea la más probable.

Buscado en `experian.atlassian.net` (cloudId `04dacc91-ecc5-4a56-b17f-85904b8c604d`):

| Consulta CQL | Resultado |
|---|---|
| `text ~ "V_CONTACTABILIDAD"` | **0 páginas en todo el sitio** |
| `text ~ "contactabilidad" OR "contactability"` restringido a los espacios de EDF (`EDCLMI` EDF Exodus, `CCBR` Bureau Rebuild) | ninguna página sobre gestión de contacto; las coincidencias son de direcciones y teléfonos |
| `text ~ "mejor hora" / "mejor dia de gestion" / "bestcontacttime" / "besttimetocontact"` | ninguna coincidencia en EDF |
| `text ~ "contactabilidad"` en todo el sitio | 25 páginas, **todas de otros productos**: Chile (`SDN152_SNCR7701`, Cobranza Digital), `PP0998` Proceso Especial Contactabilidad (Teradata, personalizado Davibank), e historias de un *índice de contactabilidad* todavía en refinamiento (`SCHDCB-8001`, espacio `SPEPRO`). Ninguna es una fuente de datos de EDF |

**La prueba que cierra el punto es el inventario de la sección
`contactInformations` de EDF.** El espacio `CCBR` documenta campo por campo el
contrato Alpha, y esa sección tiene **nueve** páginas hijas, que son nueve
campos:

| # | Campo | Qué es |
|---|---|---|
| 12.1 | `ContactType` | tipo de contacto |
| 12.2 | `ContactTypeReportedForFirstTime` | código |
| 12.3 | `ContactAsReported` | el teléfono/correo tal como se reportó |
| 12.4 | `StateName` | departamento |
| 12.5 | `CityName` | ciudad |
| 12.6 | `CityCode` | código de ciudad |
| 12.7 | `ContactEventLastUpdated` | fecha del último evento |
| 12.8 | `WebSite` | **NO APLICA (no existe campo en Alpha)** |
| 12.9 | `ContactFirstEventDate` | fecha del primer evento |

(`https://experian.atlassian.net/wiki/spaces/CCBR/pages/251264536`, hijas
consultadas el 2026-10-21.)

**Los nueve son el dato de contacto, no la gestión sobre el dato.** Ninguno
corresponde a `MEJOR_DIA_GESTION`, `MEJOR_HORA_GESTION`, `FECHA_GESTION`,
`MEJOR_RESULTADO_3MESES`, `MEJOR_RESULTADO_6MESES` ni `PESO`, que es justamente
lo que `V_CONTACTABILIDAD` aporta y lo que `MAT_INFO_CONTACTABILIDAD` publica.
Y los siete que sí existen ya los consumimos por `v_xpm_contacto_canal`.

**Consecuencia para el alcance, que es lo que había que decidir:** la meta
sigue siendo siete tablas dominio, pero **d5 (`mat_info_contactabilidad`) no
tiene hoy fuente en ningún ambiente**, ni mock ni real, y no es un defecto
nuestro ni trabajo que podamos hacer. Las otras seis no dependen de esta
respuesta.

### Lo que se construyo mientras la peticion espera (2026-10-21)

**`MAT_INFO_CONTACTABILIDAD` ya existe y se entrega, con 2 de 12 columnas
pobladas.** Decision del usuario, tomada sabiendo que las dos cambian de
semantica. No reemplaza a la peticion: la hace mas facil de responder, porque
el otro lado puede ver exactamente que falta.

| Columna | Hoy | Con la respuesta |
|---|---|---|
| `ubicacion_id` | `cod_dw_persona_ubic` | igual |
| `fecha_ultimo_contacto` | `ContactEventLastUpdated` — ultima **actualizacion del dato** | `MAX(FECHA_GESTION)` — ultimo **contacto** |
| `reportado_por` | suscriptor que **reporto** la ubicacion | suscriptor que **gestiono** |
| las otras nueve | **NULL** | el resumen de las siete etapas |

Las nueve se quedan en NULL y no en un valor por defecto a proposito: un
`'NO'` en `contactabilidad` lo leeria el Batch como *"se intento contactar y no
se pudo"*, que es falso. NULL dice *"no hay con que medir"*. Es la misma
distincion de las columnas `por_*` del censo de Ordenamiento (`F1-08`) y la
leccion de `NOV-UB-12`.

Donde esta: `strct/36_ddl_nov_contactabilidad.sql` (+ `36b` mock),
`pgm/sp_novedades_contactabilidad_{edf,mock}.sql`, etapa `contactabilidad` de
los dos orquestadores. Medido en el banco: 9.600 filas (una por ubicacion de la
etapa 9, sin fan-out), 8.600 con fecha, 9.600 con suscriptor y **cero valores
en las diez bloqueadas**; dos pasadas seguidas de `fase dt` para reproducir el
doble DPLY de Jenkins y los tableros intactos (Unificacion 174, Novedades 63,
cero FAILED).

---

## Peticion: los catalogos que quedan, con la consulta de volcado (2026-10-21)

*Redactada para enviarse tal cual. El de tipo de identificacion se cerro asi en
un solo viaje: con el nombre del objeto, las columnas que se usan y la consulta
hecha.*

**Cuatro objetos, y ninguno es un bloqueo de diseno: son volcados.** Cada uno
dice que columna deja de salir NULL.

> **TRES DE LOS CUATRO LLEGARON EL 2026-10-22 y ya estan cargados.**
> `V_Hom_Ind_Mov_Linea` (4 filas) y `V_INDICADOR_MOVILIDAD` (5 filas) en
> `26_ddl_catalogo_movilidad.sql`; `V_Hom_Tipo_Pto_Int_Linea` (34 filas) en
> `27_ddl_catalogo_hom_tipo_pto_int.sql`. Con ellos `MAT_INFO_MOVILIDAD`
> pasa de 6 a **8 de 8** columnas y `MAT_INFO_PUNTO_INTERES` de 7 a **8 de
> 10**. **Queda pendiente solo `V_TIPO_PUNTO_INTERES`**, y hoy es el unico
> modo de cerrar la duda de llave del punto 4: se cableo por
> `col07 Tipo_Punto_Interes` como hipotesis razonada, no como hecho.
>
> Dos cosas que el volcado enseño y no estaban en la peticion:
> - **`V_INDICADOR_MOVILIDAD` trae `Cambio de Direccion` dos veces** (71948 y
>   77295, misma frase salvo la tilde). El legado no lo nota porque une por
>   el código; nosotros tenemos que unir por el nombre y desempatamos por
>   `MIN(Cod_DW_Indicador_Movilidad)`.
> - **`CAM_LOC` lo comparten Dirección y Localidad**, de modo que el cuarto
>   indicador, el que no podemos portar, no aporta ni un código de Línea
>   nuevo.

### 1 y 2. Movilidad (d6) -- dos catalogos

```sql
SELECT Valor_Fuente, Descripcion_Hom_Ind_Mov_Linea
FROM   REC_VISTA.V_Hom_Ind_Mov_Linea;

SELECT Cod_DW_Indicador_Movilidad, Valor_Indicador_Movilidad,
       Descripcion_Indicador_Movilida
FROM   REC_VISTA.V_INDICADOR_MOVILIDAD;
```

| Desbloquea | Hoy |
|---|---|
| `MAT_INFO_MOVILIDAD.DESCRIPCION` | NULL (`Novedad.sql:1782`) |
| `MAT_INFO_MOVILIDAD.NOVEDAD_2` | NULL (`:1923-1924`) |

`NOVEDAD` **no** depende de ellos: ya se puebla con los literales que el propio
`P0029_INDICADORES_MOVILIDAD_111.BTQ:62-68` escribe en su filtro.

### 3 y 4. Punto de interes (d7) -- dos objetos

```sql
SELECT Valor_Fuente, Descripcion_Hom_Tipo_Pto_Int_Linea
FROM   REC_VISTA.V_Hom_Tipo_Pto_Int_Linea;

SELECT Cod_DW_Tipo_Punto_Interes, Descripcion_Tipo_Punto_Interes,
       Cod_Tipo_Punto_Interes_Host
FROM   REC_VISTA.V_TIPO_PUNTO_INTERES;
```

| Desbloquea | Hoy |
|---|---|
| `MAT_INFO_PUNTO_INTERES.TIPO` | NULL |
| `MAT_INFO_PUNTO_INTERES.Descripcion_Tipo_Punto_Interes` | el valor **crudo** del contrato, sin homologar |

**El segundo hace falta ademas para resolver una duda de llave**, y por eso no
basta con el primero: el legado une por `VTPI.Cod_Tipo_Punto_Interes_Host`
(`Novedad.sql:4889-4890`), que sale de `V_TIPO_PUNTO_INTERES` y **no** del
contrato de distancias. De nuestro lado hay dos candidatas que no son la misma
cosa -- `col07 Tipo_Punto_Interes` (el tipo) y `col12 Cod_Punto_Interes_Host`
(el punto) --, y elegir mal deja la columna en NULL igual pero con pinta de
estar cableada.

### Lo que NO hay que pedir, para no gastar el viaje

- **`V_Corr_Tipo_Pto_Int_Linea`**: es **codigo muerto**. Se une en
  `Novedad.sql:4886` y su unica lectura esta comentada en `:4890`. Verificado
  con un grep de `h1.` en el SP: cero lecturas vivas.
- **`LOCALIDAD` / comuna**: no es un catalogo que falte, es un campo que **no
  existe en EDF**. Buscado en el inventario de 1.072 columnas del datashare y
  en Confluence (espacios `CCBR` y `EDCLMI`, donde las coincidencias son
  productos y no campos). Sin fuente, `Cambio de Localidad` es el cuarto
  indicador de Movilidad y se queda fuera.
