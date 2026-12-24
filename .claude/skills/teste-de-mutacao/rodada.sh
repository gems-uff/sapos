#!/bin/bash
# A rodada inteira da campanha, uma fase depois da outra, no host do ambiente.sh:
#
#   rodada.sh tmp/mutant/r1 [tmp/mutant/area.txt]
#
#   ensaio_isolado   os metodos do ensaio.txt, um mutante por vez
#   ensaio_paralelo  os mesmos, com JOBS workers; tem de dar o mesmo resultado
#   mapa             gravar_mapa.sh
#   b                a area pela cobertura (context_map), a que vale
#   a                a area pela expressao, de conferencia
#   ensaio_fim       o ensaio de novo, em paralelo: a rodada nao mudou o resultado
#
# Para no ensaio quando ele diverge ou deixa sobra: a rodada herdaria o defeito.
# Em <pasta>: fases.tsv (inicio e fim de cada fase), uma pasta do lote.sh por fase e
# prova.txt. Sai com 0 so quando a prova inteira passou.
#
# Variaveis: N (gravar_mapa.sh), JOBS e TETO (lote.sh) e, so para o ensaio, ENSAIO
# (outra lista de metodos) e TEMPO_ENSAIO (120 s por mutante). O tempo do ensaio e
# folgado de proposito: timeout depende da carga da maquina, e o ensaio mede
# isolamento. SEM_MAPA=1 aproveita o mapa ja gravado, so quando o codigo e os specs
# sao os mesmos dele.
D=$(cd "$(dirname "$0")" && pwd)
cd "$D/../../.." || exit 1
S=.claude/skills/teste-de-mutacao
OUT=${1:?pasta de saida, dentro de tmp/mutant}
AREA=${2:-tmp/mutant/area.txt}
ENSAIO=${ENSAIO:-$S/ensaio.txt}
case "$OUT" in tmp/mutant/?*) ;; *) echo "a pasta de saida fica dentro de tmp/mutant" >&2; exit 1 ;; esac
[ -e "$OUT" ] && { echo "$OUT ja existe: uma pasta por rodada" >&2; exit 1; }
[ -s "$AREA" ] || { echo "falta a area: $AREA" >&2; exit 1; }
mkdir -p "$OUT"
printf 'fase\tinicio\tfim\tsaida\n' > "$OUT/fases.tsv"

fase() {
  local nome=$1 ini rc; shift
  ini=$(date '+%F %T')
  echo "$ini  $nome"
  "$@"; rc=$?
  printf '%s\t%s\t%s\t%s\n' "$nome" "$ini" "$(date '+%F %T')" "$rc" >> "$OUT/fases.tsv"
  return $rc
}

# lote <fase> <lista> <selecao>, com JOBS e TEMPO do ambiente
lote() {
  fase "$1" "$D/dx.sh" "${JOBS:+JOBS=$JOBS} ${TETO:+TETO=$TETO} ${TEMPO:+TEMPO=$TEMPO} $S/lote.sh $2 $3 $OUT/$1"
}
ensaio() { TEMPO=${TEMPO_ENSAIO:-120} lote "$1" "$ENSAIO" expression; }

# prova <fase>: mesmo resultado do ensaio isolado, e nada fora da pasta dos mutantes
falhou=0
prova() {
  {
    echo "== $1"
    python3 -I "$D/comparar.py" "$OUT/ensaio_isolado/sessoes" "$OUT/$1/sessoes" || falhou=1
    sobra ensaio_isolado; sobra "$1"
  } >> "$OUT/prova.txt" 2>&1
}
sobra() {
  if [ ! -f "$OUT/$1/sobras.txt" ]; then echo "$1: nao terminou"; falhou=1
  elif [ -s "$OUT/$1/sobras.txt" ]; then echo "$1: arquivo fora da pasta dos mutantes"; cat "$OUT/$1/sobras.txt"; falhou=1
  else echo "$1: sem sobra"; fi
}

JOBS=1 ensaio ensaio_isolado
ensaio ensaio_paralelo
prova ensaio_paralelo
if [ "$falhou" -ne 0 ]; then cat "$OUT/prova.txt"; echo "ensaio reprovado: a rodada nao comecou" >&2; exit 1; fi

[ -n "$SEM_MAPA" ] || fase mapa "$D/gravar_mapa.sh" || { echo "o mapa nao foi gravado: tmp/mutant/gravar_mapa.log" >&2; exit 1; }
lote b "$AREA" context_map
lote a "$AREA" expression
ensaio ensaio_fim
prova ensaio_fim
{ echo "== area"; sobra b; sobra a; } >> "$OUT/prova.txt"
cat "$OUT/prova.txt"
[ "$falhou" -eq 0 ] && echo "prova: passou" || echo "prova: reprovada"
exit "$falhou"
