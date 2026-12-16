#!/bin/bash
# Roda o mutant sobre uma lista de expressoes (uma por linha: Classe, Classe#metodo,
# Modulo*), uma rodada por linha, e guarda cada sessao do mutant numa pasta propria.
# Roda dentro do conteiner, pelo dx.sh:
#
#   dx.sh '.claude/skills/teste-de-mutacao/lote.sh tmp/mutant/area.txt expression tmp/mutant/a'
#   dx.sh '.claude/skills/teste-de-mutacao/lote.sh tmp/mutant/area.txt context_map tmp/mutant/b'
#
# Saida em <pasta>: <expressao>.log de cada rodada, resumo.tsv (uma linha por rodada,
# FIM no fim) e sessoes/, a copia das sessoes. O mutant guarda so as 100 sessoes
# mais recentes em .mutant/results e apaga as antigas a cada rodada: a copia apos
# cada rodada e o que preserva a campanha inteira para o classificar.py.
#
# JOBS (12) e TETO (1500 s por rodada) por variavel. A selecao context_map le o
# coverage/coverage.json com a secao contexts (gravar_mapa.sh).
cd /app
LISTA=${1:?lista}; SELECAO=${2:?expression ou context_map}; OUT=${3:?pasta de saida}
mkdir -p "$OUT/sessoes"
[ -f "$OUT/resumo.tsv" ] || printf "expressao\tselecao\tmutacoes\tmortos\tvivos\ttimeouts\truntime\tsaida\n" > "$OUT/resumo.tsv"
while IFS= read -r expr; do
  [ -z "$expr" ] && continue
  case "$expr" in \#*) continue ;; esac
  log="$OUT/$(printf '%s' "$expr" | tr ':#*' '__+').log"
  touch "$OUT/.inicio"
  timeout "${TETO:-1500}" bundle exec mutant run --jobs "${JOBS:-12}" --selection "$SELECAO" "$expr" \
    > "$log" 2>&1 < /dev/null
  rc=$?
  # So as sessoes desta rodada: .mutant/results guarda tambem as de rodadas
  # anteriores, de fora da campanha.
  find .mutant/results -name '*.json.gz' -newer "$OUT/.inicio" -exec cp -n {} "$OUT/sessoes/" \;
  campo() { grep -E "^$1:" "$log" | tail -1 | awk '{print $2}'; }
  printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" "$expr" "$SELECAO" "$(campo Mutations)" "$(campo Kills)" \
    "$(campo Alive)" "$(campo Timeouts)" "$(campo Runtime)" "$rc" >> "$OUT/resumo.tsv"
done < "$LISTA"
echo FIM >> "$OUT/resumo.tsv"
