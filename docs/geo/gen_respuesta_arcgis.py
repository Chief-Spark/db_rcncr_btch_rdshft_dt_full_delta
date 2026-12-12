# Simulador del sistema EXTERNO ArcGIS para el Lote 1 de DEV.
# No es un port: es el doble del proveedor. Lee el Insumo_GEO exportado por
# sp_geo_exportar_insumo y produce los dos archivos de respuesta del contrato
# Salida_Geo.pdf: geo_result_* (32 columnas) y distancias_result_* (12).
import csv, gzip, hashlib, sys

ENT, SAL = sys.argv[1], sys.argv[2]
LOTE, AMB, FECHA = '1', 'dev', '20261212'

# Centroides aproximados de la capital de cada departamento. Son datos
# publicos y aproximados: sirven para que el punto caiga en su region, no
# para precision cartografica.
CEN = {
 'BOGOTA, D.C.':(4.7110,-74.0721),'RISARALDA':(4.8133,-75.6961),
 'CUNDINAMARCA':(4.8520,-74.0400),'ANTIOQUIA':(6.2442,-75.5812),
 'VALLE DEL CAUCA':(3.4516,-76.5320),'ATLANTICO':(10.9685,-74.7813),
 'CESAR':(10.4631,-73.2532),'SANTANDER':(7.1193,-73.1227),
 'BOLIVAR':(10.3910,-75.4794),'CALDAS':(5.0689,-75.5174),
 'META':(4.1420,-73.6266),'QUINDIO':(4.5339,-75.6811),
 'TOLIMA':(4.4389,-75.2322),'NARINO':(1.2136,-77.2811),
 'NARIÑO':(1.2136,-77.2811),'HUILA':(2.9273,-75.2819),
 'CAUCA':(2.4448,-76.6147),'BOYACA':(5.5353,-73.3678),
 'NORTE DE SANTANDER':(7.8939,-72.5078),'CORDOBA':(8.7479,-75.8814),
 'MAGDALENA':(11.2408,-74.1990),'SUCRE':(9.3047,-75.3978),
 'LA GUAJIRA':(11.5444,-72.9072),'CAQUETA':(1.6144,-75.6062),
 'CASANARE':(5.3378,-72.3959),'ARAUCA':(7.0847,-70.7591),
 'PUTUMAYO':(1.1492,-76.6482),'CHOCO':(5.6947,-76.6611),
 'SAN ANDRES':(12.5847,-81.7006),'AMAZONAS':(-4.2033,-69.9406),
 'GUAVIARE':(2.5729,-72.6459),'VICHADA':(6.1890,-67.4859),
 'VAUPES':(1.2531,-70.2340),'GUAINIA':(3.8653,-67.9239),
 'ARCHIPIELAGO DE SAN ANDRES, PROVIDENCIA Y SANTA CATALINA':(12.5847,-81.7006),
}
COL = (4.5709,-74.2973)           # centro del pais, para lo no mapeado
# col07 Tipo_Punto_Interes lleva el VALOR_FUENTE del catalogo de
# homologacion (27_ddl_catalogo_hom_tipo_pto_int.sql), que son codigos SIC de
# cuatro digitos, NO la descripcion. sp_novedades_punto_interes_edf.sql:128
# une por ahi, y con la descripcion el LEFT JOIN no casa y mat_info_punto_
# interes.tipo sale NULL en todas las filas (medido en DEV, 2026-12-12).
SIC = [
 ('3578','CAJ_ELE'),('4493','ENTRET'),('5511','CONSE'),('5512','CONSE'),
 ('5571','CONSE'), ('5800','RESTAU'),('5813','ENTRET'),('6000','ENT_FIN'),
 ('6512','CEN_COM'),('7832','ENTRET'),('7929','ENTRET'),('7933','ENTRET'),
 ('7940','ENTRET'),('7947','PARQUE'),('7985','ENTRET'),('7992','CLUB'),
 ('7994','ENTRET'),('7996','ENTRET'),('7997','ENTRET'),('7998','ENTRET'),
 ('8060','SALUD'), ('8231','ENTRET'),('8410','ENTRET'),('9121','SER_ADM'),
 ('9211','SER_ADM'),('9221','SER_ADM'),('9517','PARQUE'),('9525','SER_ADM'),
 ('9583','SALUD'), ('9714','MENSAJE'),('9986','TELCO'),('9993','SER_ADM'),
 ('9994','SER_ADM'),('9996','RESTAU'),
]
PIS = [c for c, _ in SIC]
DESC = dict(SIC)
NPI = 3                            # puntos de interes por ubicacion con match

def h(s, n):                       # entero determinista en [0, n)
    return int(hashlib.md5(s.encode()).hexdigest(), 16) % n

def limpio(s):                     # el COPY va con REMOVEQUOTES, no es CSV pleno
    return s.replace('|', ' ').replace('"', ' ').strip()

filas = list(csv.reader(open(ENT, encoding='utf-8'), delimiter='|', quotechar='"'))[1:]
geo, dist = [], []
nm = nu = 0

for cod, lote, direc, muni, depto in filas:
    d, m, dp = direc.strip(), muni.strip(), depto.strip()
    # Sin direccion util o sin geografia: ArcGIS no puede ubicarla -> U.
    # Del resto, un 8% tampoco casa, que es el no-match normal del proveedor.
    sin_dato = d in ('N', '') or dp in ('N', '') or m in ('N', 'SIN CIUDAD', '')
    status = 'U' if (sin_dato or h(cod + 'match', 100) < 8) else 'M'
    # Las coordenadas se escriben SIEMPRE, tambien en las filas U, y eso no
    # es capricho: sp_geo_cargar_georreferenciacion.sql:362-367 evalua
    # latitud_raw::DECIMAL(38,8) en el MISMO AND que el REGEXP que deberia
    # protegerlo, y Redshift no garantiza el orden de evaluacion de los
    # operandos. Un campo vacio aborta el SP entero, y \N tampoco sirve: el
    # COPY lo entrega como texto literal y el cast muere con
    # "Invalid digit, Value '\', Pos 0, Type: Decimal" (medido en DEV,
    # 2026-12-12). El cargador NO guarda la coordenada de una U
    # (stg_geo_valida la anula con CASE WHEN es_match, y el UPDATE de :497
    # solo toca status y estado), de modo que escribirla no contamina nada.
    clat, clon = CEN.get(dp, COL)
    lat = f"{clat + (h(cod+'la', 30000)-15000)/100000.0:.6f}"
    lon = f"{clon + (h(cod+'lo', 30000)-15000)/100000.0:.6f}"
    if status == 'M':
        nm += 1
    else:
        nu += 1
    f = [''] * 32
    f[0]  = cod                                   # 01 Cod_DW_Ubic
    f[1]  = lote                                  # 02 Lote
    f[2]  = limpio(direc)[:200]                   # 03 Direccion
    f[3]  = ''                                    # 04 Cod_Dane_Ciudad
    f[4]  = 'GEOCODE'                             # 05 Descripcion_Proceso
    f[5]  = 'URBANA' if status == 'M' else ''     # 06 Zona
    f[11] = lat                                   # 12 Latitud (siempre)
    f[12] = lon                                   # 13 Longitud (siempre)
    f[25] = status                                # 26 Status (M | U)
    f[26] = (limpio(direc)[:120] + ', ' + limpio(muni)) if status == 'M' else ''
    geo.append(f)                                 # 27 Match_Addr
    if status == 'M':
        for k in range(NPI):
            # Rotacion determinista: garantiza NPI tipos DISTINTOS por
            # ubicacion. Tres tiradas independientes repetirian tipo y la
            # llave (ubic, tipo, host) que el cargador exige unica caeria.
            tipo = PIS[(h(cod, len(PIS)) + k) % len(PIS)]
            dist.append([
                cod, lote, limpio(direc)[:200], lat, lon, 'DISTANCIAS',
                tipo,                                              # 07 Tipo
                DESC[tipo] + ' ' + limpio(muni)[:40],              # 08 Nombre
                f"{float(lat) + (h(cod+tipo+'pla',1200)-600)/100000.0:.6f}",
                f"{float(lon) + (h(cod+tipo+'plo',1200)-600)/100000.0:.6f}",
                str(60 + h(cod + tipo, 4900)),                     # 11 metros
                str(100000 + h(cod + tipo + 'host', 800000)),      # 12 Cod_Host
            ])

def esc(fila):
    return '|'.join('"' + c + '"' for c in fila) + '\n'

with gzip.open(f"{SAL}/geo_result_{AMB}_{LOTE}_{FECHA}.csv.gz", 'wt', encoding='utf-8') as w:
    w.write(esc([f"col{i:02d}" for i in range(1, 33)]))
    for f in geo: w.write(esc(f))

with gzip.open(f"{SAL}/distancias_result_{AMB}_{LOTE}_{FECHA}.csv.gz", 'wt', encoding='utf-8') as w:
    w.write(esc(['cod_dw_ubic','lote','direccion','latitud','longitud','proceso',
                 'tipo_punto_interes','nombre_punto_interes','lat_pi','lon_pi',
                 'distancia','cod_punto_interes_host']))
    for f in dist: w.write(esc(f))

print(f"georreferenciacion: {len(geo)} filas  (M={nm}  U={nu}  {100*nm/len(geo):.1f}% match)")
print(f"distancias        : {len(dist)} filas  ({NPI} por ubicacion con match)")
llaves = set((d[0], d[6], d[11]) for d in dist)
print(f"llave (ubic,tipo,host) unica: {len(llaves) == len(dist)}  ({len(llaves)})")
print(f"tipos distintos usados: {len(set(d[6] for d in dist))} de {len(PIS)} del catalogo")
