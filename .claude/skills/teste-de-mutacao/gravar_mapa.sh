#!/bin/bash
# Grava o mapa de cobertura por exemplo (coverage/coverage.json, secao contexts)
# que o mutant le com --selection context_map: a suite sem os feature specs, em
# parallel_rspec, com COVERAGE_TRACK_TESTS=1. Roda no host do ambiente.sh:
#
#   N=4 .claude/skills/teste-de-mutacao/gravar_mapa.sh
#
# N: workers do parallel_rspec (padrao, as CPUs do conteiner; ate BANCOS).
#
# Os feature specs ficam de fora porque o conteiner nao tem navegador; sem
# navegador eles falham, e falham tambem exemplos de request que caem no mesmo
# worker. O --exclude-pattern do parallel_rspec e expressao regular, nao glob.
# O simplecov junta o mapa dos workers no fim. Worker que morre no meio (falta de
# memoria: conte 1 GB por worker) levaria consigo os exemplos dele, e o metodo que
# so eles cobrem pareceria sem teste: o script falha se algum nao terminou. O
# SIMPLECOV_MERGE_TIMEOUT evita a mesma perda quando um worker termina mais de 10
# minutos antes do outro. Grave logo antes de rodar o
# mutant e sem mudar codigo no meio: o mapa aponta linhas, e linha que mudou de
# lugar perde os specs dela.
set -e
D=$(dirname "$0")
W=$(cd "$D/../../.." && pwd)
N=${N:-$("$D/dx.sh" nproc)}
mkdir -p "$W/tmp/mutant"
rm -rf "$W/coverage"
ini=$(date +%s)
DB=sapos_test "$D/dx.sh" "env -u SKIP_COVERAGE COVERAGE_TRACK_TESTS=1 SIMPLECOV_MERGE_TIMEOUT=86400 \
  PARALLEL_TESTS_EXECUTABLE='sh .claude/skills/suite-mariadb/por_worker.sh bundle exec rspec' \
  flock -n tmp/mutant/.trava bundle exec parallel_rspec -n $N --serialize-stdout --combine-stderr --exclude-pattern '^spec/features/' spec" \
  > "$W/tmp/mutant/gravar_mapa.log" 2>&1 < /dev/null || true
echo "parede: $(( $(date +%s) - ini )) s"
iniciados=$(sed -nE 's/^([0-9]+) process(es)? for .*/\1/p' "$W/tmp/mutant/gravar_mapa.log" | head -1)
terminados=$(grep -c "^Finished in " "$W/tmp/mutant/gravar_mapa.log" || true)
if [ "${iniciados:-0}" -eq 0 ] || [ "$iniciados" -ne "$terminados" ]; then
  echo "mapa incompleto: $terminados de ${iniciados:-0} workers terminaram (tmp/mutant/gravar_mapa.log)" >&2
  exit 1
fi
grep -E "^[0-9]+ examples, " "$W/tmp/mutant/gravar_mapa.log" | tail -1
python3 -I -c 'import json, sys; c = json.load(open(sys.argv[1]))["contexts"]; print(f"mapa: {len(c)} exemplos")' \
  "$W/coverage/coverage.json"
