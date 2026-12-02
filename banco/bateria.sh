#!/usr/bin/env bash
# ============================================================
# LA BATERIA MOCK, A MANO. Existe porque 'banco.sh fase dt' YA NO LA CORRE.
#
# El 2026-11-20 el deploy.par de dt paso de 17 entradas a UNA
# (run_reconocer_e2e_real_full.sql), y 'fase dt' recorre el .par: de modo que
# desde ese dia la fase mas larga del banco compila UN archivo, la cadena real,
# y la cadena real del banco corre sobre un stub de CERO filas. En otras
# palabras: el banco dejo de tener prueba funcional y nadie lo noto.
#
# Este runner reconstruye el orden de las 13 entradas mock que salieron de ese
# .par -- el orden importa, y el .par viejo es su fuente: se recupera con
#   git show <commit anterior a c90db8e>:deploy/redshift/SLCOPRBA-1353/deploy.par
#
# Reutiliza lo del banco y no duplica nada: transpila.py, el mismo psql, el
# mismo BANCO_N. Requisito: 'banco.sh fase strct' y 'fase pgm' en verde antes.
#
# Uso:  ./bateria.sh            (N=100, minutos)
#       BANCO_N=1000 ./bateria.sh   (el N del repo, horas)
# ============================================================
set -uo pipefail
BANCO="$(cd "$(dirname "$0")" && pwd)"
SQL="$(cd "$BANCO/../deploy/redshift" && ls -d */ | head -1)"
PAQ="$BANCO/../deploy/redshift/${SQL%/}/SQL"
OUT="$BANCO/out/bateria"; mkdir -p "$OUT"
PSQL=(psql -X -q -h /tmp -p 55432 -U postgres)
BD=ds_dba_rncr_batch
N="${BANCO_N:-100}"
V='\033[32m'; R='\033[31m'; A='\033[33m'; O='\033[0m'

# El orden es el del deploy.par anterior a c90db8e. Las tres migraciones y la
# cadena real quedan fuera a proposito: las corre 'fase dt'.
ENTRADAS=(
  reset_mock.sql
  seed_mock_matriz.sql
  seed_mock_matriz_r2.sql
  seed_mock_matriz_r3.sql
  seed_mock_matriz_ord.sql
  run_reconocer_e2e_mock_full_delta.sql
  validacion_unificacion_mock_ca.sql
  validacion_certificacion_ord.sql
  run_unif_convergencia_mock.sql
  run_geo_ciclo_mock.sql
  validacion_certificacion_51.sql
  validacion_certificacion_nov.sql
  run_cert_asercion_final.sql
)

falla=0
for e in "${ENTRADAS[@]}"; do
  dest="$OUT/$e"
  if ! python3 -I "$BANCO/transpila.py" "$PAQ/$e" "$dest" 2>>"$OUT/transpila.log"; then
    printf "  ${R}TRANSPILA${O} %s\n" "$e"; falla=1; break
  fi
  # Misma sustitucion de volumen que corre_archivo, y por el mismo motivo:
  # sobre la COPIA de out/, nunca sobre el paquete.
  [ "$N" != 1000 ] && sed -i -E "s/\bn\.i < 1000\b/n.i < $N/g" "$dest"
  "${PSQL[@]}" -d "$BD" -v ON_ERROR_STOP=1 --echo-errors -f "$dest" > "$OUT/$e.log" 2>&1
  if grep -q '^psql:.*ERROR' "$OUT/$e.log"; then
    printf "  ${R}FALLA${O} %s\n" "$e"
    grep -m3 '^psql:.*ERROR' "$OUT/$e.log" | sed -n 's|^psql:[^:]*:\([0-9]*\): ERROR:  |    linea \1: |p'
    falla=1; break
  fi
  printf "  ${V}ok${O}   %s\n" "$e"
done

echo
echo "--- TITULARES (la tercera cifra es 'pendientes', no FAILED) ---"
for f in validacion_certificacion_51 validacion_certificacion_ord validacion_certificacion_nov; do
  [ -f "$OUT/$f.sql.log" ] && grep -iE 'TITULAR|CERTIFICACION|[0-9]+\|[0-9]+\|[0-9]+|[0-9]+/[0-9]+/[0-9]+' "$OUT/$f.sql.log" | tail -4
done
[ "$falla" = 0 ] && printf "bateria ${V}OK${O}  N=%s\n" "$N" || printf "bateria ${R}CON FALLO${O}\n"
exit $falla
