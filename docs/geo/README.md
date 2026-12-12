# Simulador de la respuesta de ArcGIS para la via REAL

`gen_respuesta_arcgis.py` es el doble del sistema EXTERNO, no un port. Lee el
Insumo_GEO que `sp_geo_exportar_insumo` dejo en S3 y produce los dos archivos
de respuesta del contrato `Salida_Geo.pdf`. Existe porque ArcGIS todavia no
procesa y sin respuesta `mat_info_punto_interes` sale en cero, que es lo que
se ve en DEV y en QA desde el principio.

**Es el hermano de `sp_geo_simular_arcgis_mock`**, que hace lo mismo dentro de
Redshift para la bateria. Este sirve a la via real, donde el viaje a S3 si
ocurre.

```
gzip -dc delta_geo_dev_<lote>_<AAAAMMDD>.csv.gz000.gz > insumo.csv
python3 gen_respuesta_arcgis.py insumo.csv <directorio_salida>
```

Deja `geo_result_<amb>_<lote>_<fecha>.csv.gz` (32 columnas) y
`distancias_result_<amb>_<lote>_<fecha>.csv.gz` (12).

## Cuatro cosas que hay que respetar o el lote se cae

1. **El archivo va a `reconocer_output/` con un usuario de AWS, NUNCA con el
   rol.** La politica del rol es por prefijo y por accion: escribe en
   `reconocer_input/` y lee de `reconocer_output/`, de modo que no puede
   escribir donde si puede leer. No es un apano: es la prueba realista,
   porque el `COPY` solo ejercita archivos que puso otro.
2. **Ni una fila de mas ni de menos en `geo_result_`.** El gate de conteo de
   `sp_geo_cargar_georreferenciacion.sql:253-271` compara `COUNT(*)` del
   staging contra `conteo_esperado`, que es el numero de candidatos que el
   export grabo (`sp_geo_exportar_insumo.sql:392`). Si difiere, el lote queda
   `fallido` con `fase_fallo = 'georreferenciacion'` y `geo_atributos` sin un
   solo cambio.
3. **Borrar el archivo en cuanto se cargue.**
   `sp_rcn_geo_02_buscar_resultados.sql:141` hace `COPY` de TODOS los archivos
   del prefijo, sin filtrar por nombre: lo que quede ahi se lo come la
   corrida siguiente como si fuera respuesta de ArcGIS.
4. **Los prefijos son exactos**: `geo_result_` y `distancias_result_`
   (`:141`, `:165`). Otro nombre y el COPY no lo ve.

## Lo que el simulador respeta del contrato

| Que | Donde lo exige |
|---|---|
| 32 columnas, delimitador `\|`, entrecomillado, cabecera, GZIP | `sp_rcn_geo_02_buscar_resultados.sql:114-139`. El staging crudo declara 33 y `FILLRECORD` deja la 33 en NULL |
| Status en `col26` (`M` o `U`), con `col27` como alternativa | `sp_geo_cargar_georreferenciacion.sql:324` |
| Latitud `col12`, longitud `col13`, **con punto decimal**: la coma se rechaza | `:359`, Req 5.4 |
| Una fila `U` NO necesita coordenadas | `:373`, Req 3.6 |
| Llave `(cod_dw_ubic, tipo_punto_interes, cod_punto_interes_host)` unica | `sp_geo_cargar_distancias.sql:392-402` |
| `distancia_punto_interes` entero en `[0, 2147483647]` | `:323-347` |

**Ni `\|` ni `"` dentro de un campo**: el `COPY` va con `REMOVEQUOTES`, que no
es un lector CSV pleno. El generador los sustituye por espacio.

## La columna 07 lleva el CODIGO del catalogo, no la descripcion

`sp_novedades_punto_interes_edf.sql:128-129` homologa con
`LEFT JOIN catalogo_hom_tipo_pto_int ON valor_fuente = d.tipo_punto_interes`,
y esos 34 `valor_fuente` son **codigos SIC de cuatro digitos**
(`27_ddl_catalogo_hom_tipo_pto_int.sql:63-99`): 3578 cajero, 6000 banca,
5800 restaurantes. **Medido en DEV el 2026-12-12**: con las descripciones
(`CAJ_ELE`, `ENT_FIN`) en col07, el join no casa y
`mat_info_punto_interes.tipo` sale **NULL en las 223.587 filas**, sin un
error y sin perder una fila.

**Y LO QUE ESTO NO PRUEBA, QUE ES LO QUE IMPORTA.** Ese DDL deja escrito que
la llave del join **es una hipotesis**: en el legado
`Cod_Tipo_Punto_Interes_Host` es columna de `V_TIPO_PUNTO_INTERES`
(`Novedad.sql:4806`), un catalogo que no se ha entregado, y nosotros unimos
por la col07 del contrato de ArcGIS. **El simulador no cierra esa pregunta,
porque el contenido de col07 lo elegimos nosotros.** Solo la cierra un
archivo de distancias REAL, con la consulta que ese mismo DDL deja escrita.

## El criterio de match, que es una decision y no el contrato

Status `U` donde la direccion es `'N'` o vacia, o el municipio o el
departamento no sirven -- no hay donde ubicarla --, mas un 8% del resto, que
es el no-match normal de un geocodificador. Las `M` reciben el centroide
aproximado de la capital de su departamento mas un desplazamiento
determinista derivado del `cod_dw_ubic`, de modo que dos corridas sobre el
mismo insumo dan el mismo archivo.

**Las coordenadas son VEROSIMILES, no reales.** Caen en su region y sirven
para ejercitar la Regla 3, el reenganche y `mat_info_punto_interes`; no para
nada cartografico.

## Lo que esto mueve, y hay que saberlo antes de lanzarlo

- **`mat_info_punto_interes` deja de salir en cero**: arranca
  `FROM bdm_datos.geo_distancias` (`sp_novedades_punto_interes_edf.sql:117`),
  que es justo lo que llena el cargador de distancias.
- **`mat_info_movilidad` NO se llena con esto.** Su disparador es que cambie
  el TEXTO de la direccion entre dos corridas
  (`sp_novedades_movilidad_edf.sql:142`); ciudad, codigo DANE y estrato solo
  CLASIFICAN el evento (`:134-137`). Dar coordenadas nuevas no mueve ni una
  fila.
- **La Regla 3 va a encontrar pares que antes no tenia**, de modo que
  `unificacion_direccion` cambia. Es lo esperado, no una regresion, pero
  **rompe la linea base del censo**: una comparacion de huella contra una
  corrida anterior deja de valer.

## La corrida del 2026-12-12, medida

| | |
|---|---|
| candidatos del insumo (Lote 1, DEV) | **142.437**, `cod_dw_ubic` unico |
| georreferenciacion generada | **142.437** filas: **102.992 `M`** (72,3%) y **39.445 `U`** |
| distancias generadas | **308.976** filas, **3 puntos de interes** por ubicacion con match |
| los 12 tipos de punto de interes | los del catalogo `catalogo_hom_tipo_pto_int`, repartidos ~25.800 cada uno |
| rango de las `M` | lat `[1,07 , 11,67]`, lon `[-77,41 , -70,72]` |

**Las `U` salen del dato, no de un porcentaje inventado:** 14.703 candidatos
traen la direccion en `'N'` y 30.497 el departamento en `'N'`.

## EL CARGADOR NO TOLERA UNA FILA `U` SIN COORDENADAS, DE NINGUNA FORMA

**Y eso es un defecto del paquete que mordera en produccion, no una rareza
del simulador.** Las filas `U` son justo las que ArcGIS no pudo geocodificar,
de modo que lo normal es que lleguen sin latitud ni longitud. Medido en DEV
el 2026-12-12, las tres formas de decir "sin coordenada" revientan:

| Como se escribe | Que pasa |
|---|---|
| `""` (comillas vacias) | `REMOVEQUOTES` deja cadena vacia -> `''::DECIMAL` aborta el SP |
| `\N` sin comillas | **el COPY lo entrega como TEXTO LITERAL**: `Invalid digit, Value '\', Pos 0, Type: Decimal` |
| NULL de verdad | el cast se evalua igual, por lo de abajo |

**La causa es siempre la misma:** `sp_geo_cargar_georreferenciacion.sql:362-367`
evalua `latitud_raw::DECIMAL(38,8)` en el **mismo `AND`** que el
`REGEXP_COUNT` que deberia protegerlo, y Redshift no garantiza el orden de
evaluacion de los operandos de un `AND`. Es la clase **D-DEMO-01** por
tercera vez; la forma que SI aguanta es la de
`sp_unificacion_r2_construir_diccionario_complementos.sql:87`: la guarda en
OTRA rama del `CASE`.

**El mock no podia verlo**: `sp_geo_simular_arcgis_mock` devuelve coordenadas
en todas las filas, de modo que la rama no se ejercita ni en principio.
Cuarto punto ciego del mismo tipo.

**El simulador lo esquiva escribiendo coordenadas SIEMPRE, tambien en las
`U`**, y eso no contamina: `stg_geo_valida` las anula con
`CASE WHEN c.es_match` y el `UPDATE` de `:497-507` solo toca `status_match` y
`estado_geo`.

**~~El arreglo del SP sigue pendiente~~ HECHO (2026-12-12, pgm
SLCOPRBA-1450).** Las tres expresiones de `sp_geo_cargar_georreferenciacion`
y las tres de su espejo llevan ya el `CAST` en el `THEN` de su propio `CASE`,
no en el `AND`. **Lo que cambia: una fila sin coordenada se rechaza SOLA y el
Lote sigue**, en vez de abortar la carga entera. Barrido de la clase hecho en
el paquete: no queda otro cast dentro de un `AND`.

## El nulo se escribe `\N`, y por que cuesta un lote entero

**Un campo vacio va como `\N` SIN comillas**, que es el `null_string` que
declara `geo_config`. Entrecomillarlo (`""`) lo deja en cadena vacia tras
`REMOVEQUOTES`, y eso **aborta el cargador entero**: las filas `U` no llevan
coordenadas, y `sp_geo_cargar_georreferenciacion.sql:362-367` castea
`latitud_raw::DECIMAL(38,8)` en el **mismo `AND`** que el `REGEXP_COUNT` que
deberia protegerlo. Redshift no garantiza el orden de evaluacion de los
operandos de un `AND`, de modo que el cast se evalua sobre `''` y revienta.
`NULL::DECIMAL` no revienta; `''::DECIMAL` si.

**Medido el 2026-12-12:** con `""` el SP murio creando `stg_geo_clasif` --
sobrevivieron `stg_arcgis_georeferenciacion` y `stg_geo_norm`, la siguiente no
--, el lote se quedo en `procesado por ArcGIS_Externo` con `conteo_cargado`
ya escrito, cero `UPDATE` aplicados y `status_match` NULL en las 142.437.
**El build salio verde**: GEO no es bloqueante y el ciclo se traga la
excepcion con `RAISE INFO` (`16_sp_unificacion_ciclo.sql:396-400`).

**Es la clase D-DEMO-01 por tercera vez** -- una guarda que vive en el mismo
`AND` que la expresion que protege -- y deja un defecto latente del paquete
anotado: si ArcGIS entrega un vacio en vez de `\N`, el cargador real se cae
igual. La forma correcta es la de
`sp_unificacion_r2_construir_diccionario_complementos.sql:87`: la guarda en
OTRA rama del `CASE`.

## Para reintentar un lote que quedo a medias

`sp_rcn_geo_02_buscar_resultados` solo recorre lotes en estado **`exportado`**
(`:184`). Un lote en `procesado por ArcGIS_Externo` **no se reintenta solo**:
hay que devolverlo antes de relanzar la cadena.

```sql
UPDATE bdm_datos.geo_lote_control
   SET estado = 'exportado', fase_fallo = NULL, conteo_cargado = NULL,
       ultimo_error = NULL, fecha_actualizacion = GETDATE()
 WHERE lote = 1;
```
