# Handoff: el grano de `mat_info_ubicacion` cambio, y lo que eso toca aguas abajo

**Fecha: 2026-12-13. Ambiente donde esta medido: DEV, con dato real de EDF.**
Documento autocontenido: no asume ningun `CLAUDE.md` de los repos de Reconocer.
Escrito para llevarlo a la conversacion del **consumidor de DynamoDB** y a la del
**Batch de produccion**.

---

## 1. La conclusion, en una linea

**`bdm_datos.mat_info_ubicacion` paso de UNA FILA POR DIRECCION a UNA FILA POR
CONTACTO**, y con ella `mat_ubicacion_agregada`. El volumen se multiplica por
~4,2 y la columna `clase` pasa de tener un solo valor util a tener cuatro.
Ya esta desplegado y verificado en DEV; **no esta en QA, DEMO ni PDN**.

## 2. Que cambio exactamente

Hasta ahora las dos tablas solo llevaban **direcciones**: los telefonos,
celulares y correos vivian en otra tabla y otro grano, y nunca entraban. Peor:
la columna `clase` decia `TEL` sobre filas que **eran direcciones** (judiciales
y comerciales), porque una vista renombraba el tipo de DIRECCION como si fuera
el CANAL. Es lo que destapo una consulta que mostraba `clase = 'TEL'` con una
direccion dentro del campo `dato`.

El arreglo trae TEL, CEL y EMAIL como **filas adicionales**, cada una con su
propia llave, y deja `clase` diciendo la verdad.

## 3. Los numeros, medidos en DEV

| Tabla | Antes | Ahora | Factor |
|---|---|---|---|
| `mat_info_ubicacion` | 60.452 | **254.515** | 4,2x |
| `mat_ubicacion_agregada` | 59.282 | **238.909** | 4,0x |

Reparto por `clase` en `mat_info_ubicacion`:

| Clase | Filas |
|---|---|
| DIR | 85.602 |
| EMAIL | 83.405 |
| CEL | 64.986 |
| TEL | 20.522 |

Y en `mat_ubicacion_agregada`, donde el grano es otro (siete columnas, ver 4b):

| Clase | Filas = llaves |
|---|---|
| DIR | 83.672 |
| EMAIL | 76.701 |
| CEL | 60.659 |
| TEL | 17.877 |

**Las dos cuadran al digito**: `filas = llaves` en las cuatro clases de la
agregada, y `254.515 filas / 254.515 ids / 0 repetidos` en la otra.

## 4. Las dos llaves, que es lo que importa para un UPSERT

### 4a. `mat_info_ubicacion`

La llave es la columna **`id`**, y hoy vale
`FNV_HASH(<id del contacto> || ':' || <index del contacto>)`.
**Antes esa llave identificaba una direccion; ahora identifica un contacto.**
Es unica: medido, 254.515 ids distintos sobre 254.515 filas, cero repetidos.

**Y no lo era gratis:** la fuente de canales repetia filas (600 duplicados
exactos en mock, y en la via real una misma pareja `(id, index)` podia aparecer
dos veces por encadenar tres relaciones sin agrupar). Se resolvio con una
ventana que deja una fila por llave. **Una llave derivada es unica solo si su
fuente no repite, y eso se mide, no se supone.**

### 4b. `mat_ubicacion_agregada`

Esta NO tiene llave de una columna. Su UPSERT borra e inserta por **SIETE
columnas**:

```
(info_basica, tipo_identificacion, numero_identificacion,
 ubicacion_dato, ubicacion_codigodane, ubicacion_ciudad,
 ubicacion_departamento)
```

Si el proceso de carga a Dynamo derivaba su `sk` de menos columnas que esas
siete, **dos filas distintas pueden colapsar en la misma clave**.

## 5. El riesgo concreto para DynamoDB

La carga hace **UPSERT por `pk`/`sk`**. Tres cosas a revisar del lado del
consumidor:

1. **Si el `sk` se derivaba del supuesto "una ubicacion = una direccion"**,
   ahora llegan hasta cuatro filas por persona y ubicacion donde antes llegaba
   una. Segun como se construya el `sk`, eso es una colision silenciosa (se
   pisan entre si) o una duplicacion.
2. **El volumen x4** afecta capacidad de escritura y coste, no solo correccion.
3. **Un BORRADO SIGUE SIENDO INVISIBLE**, y esto es anterior al cambio de
   grano: la exportacion en modo DELTA solo manda lo que se movio, de modo que
   si una fila **desaparece** de la tabla origen, el delta no la menciona y
   Dynamo la conserva para siempre. El proceso legado resolvia esto
   reconstruyendo la foto completa en cada corrida. Las dos salidas son un
   **FULL periodico que reconcilie** o un **tombstone en el archivo de
   control**. **Decision del equipo del consumidor, planteada y no cerrada.**

## 6. Tres divergencias abiertas, dichas como tales

No son defectos a corregir hoy: son diferencias conscientes respecto al proceso
legado, y conviene que el consumidor las conozca.

| Divergencia | Que implica |
|---|---|
| El reparto **TEL contra CEL se infiere de la forma del numero**; el legado lo leia de un catalogo | un fijo y un celular pueden caer en la clase contraria si el numero no sigue el patron |
| La **geografia de las filas de canal se hereda** de la direccion del mismo reporte, en vez de venir en la propia fila | ciudad, departamento y codigo DANE de un telefono son los de "una" de sus direcciones |
| `tipo`, `zona` e `indicativo` salen **NULL** | sus catalogos no se entregaron. No es un bug del port |

**Y una consecuencia de la primera que ya se corrigio:** `latitud`, `longitud` y
`zona` van ahora en **NULL para las filas de canal**. Un telefono no tiene
coordenada propia, y heredarla de una de sus direcciones era inventar dato --
ademas de romper el UPSERT de la agregada, porque la coordenada variaba dentro
de una llave que no la incluye. En DIR las coordenadas siguen: 76.876 de 83.672
las tienen (91,9%; el resto son las que el geocodificador no resolvio).

## 7. Lo que ya esta verificado y lo que no

| | Estado |
|---|---|
| Logica en mock | **verde**, huella identica antes y despues |
| DEV con dato real | **verde**: `filas = llaves` en las cuatro clases, `mat_info_ubicacion` sin repetidos, la suma por clase cuadra con su fuente (238.909) |
| QA / DEMO / PDN | **no desplegado** |

**Un detalle operativo que hubo que pagar y conviene repetir donde se
despliegue:** antes de la corrida de verificacion hay que hacer

```sql
TRUNCATE TABLE bdm_datos.mat_ubicacion_agregada;
```

Sin eso, el borrado por llave del cargador deja residuo de filas viejas y el
conteo no distingue "el arreglo no sirvio" de "quedo basura de antes". Con dos
defectos sobre la misma tabla, se separan vaciandola, no razonando sobre la
resta.

`mat_info_ubicacion` **no** hace falta truncarla: su llave de una columna es
determinista y el UPSERT reemplaza la fila entera.

## 8. Para la tarea del Batch de produccion

Cuatro cosas que afectan el paso a produccion y no son de codigo:

1. **La cadena del consumidor esta ARMADA en produccion.** El bucket de
   disparadores quedo con notificacion cableada, de modo que lo que la
   exportacion escriba **dispara lambdas, Step Functions, Glue y la carga a
   DynamoDB**. Deja de ser una escritura a un bucket inerte, y conviene que la
   solicitud de cambio lo diga.
2. **Ese bucket va cifrado con KMS**, no con cifrado simple como el de
   georreferenciacion, y creo su propia llave. Una escritura contra un bucket
   con KMS necesita permiso de generar llave de datos en la politica del rol:
   si falla, el sintoma sera `AccessDenied` y hay que mirar ahi, no en el
   nombre del bucket.
3. **El token del ambiente no se deduce del nombre del ambiente.** La misma
   cuenta aparece con hasta cuatro etiquetas distintas (la carpeta del
   pipeline, el alias de la cuenta, la etiqueta de los recursos y lo que
   nuestras tablas de configuracion guardan). **Manda lo que la
   infraestructura CREA**, y eso solo se sabe leyendo la salida de un despliegue
   de infraestructura de esa cuenta. Produccion esta medido; **la cuenta de QA
   no**, y ahi hay una divergencia entre dos de nuestras tablas de
   configuracion que nadie ha cerrado.
4. **Un defecto preexistente, anotado y no corregido:** el identificador de
   corrida de la exportacion se construye con precision de segundo, de modo que
   **dos corridas dentro del mismo segundo colisionan** -- la tabla de control
   no tiene llave primaria y el cierre actualizaria las dos filas.

## 9. Lo que NO esta en el alcance de este cambio

- El modo incremental con cambios reales **no se puede certificar en DEV**: los
  datos de origen casi no se mueven, de modo que todo incremental lanzado alli
  mide el suelo. Se certifica en mock, y el coste real solo se mide en
  produccion.
- La prioridad de las filas de direccion sigue calculandose con el minimo entre
  canales, a proposito. Es medible y es trabajo futuro.
