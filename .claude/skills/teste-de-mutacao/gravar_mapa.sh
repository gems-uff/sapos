#!/bin/bash
# Grava o mapa de cobertura por exemplo (coverage/coverage.json, secao contexts)
# que o mutant le com --selection context_map: a suite sem os feature specs, em
# parallel_rspec, com COVERAGE_TRACK_TESTS=1. Roda no host do ambiente.sh:
#
#   N=24 .claude/skills/teste-de-mutacao/gravar_mapa.sh
#
# Os feature specs ficam de fora porque o conteiner nao tem navegador; sem
# navegador eles falham, e falham tambem exemplos de request que caem no mesmo
# worker. O --exclude-pattern do parallel_rspec e expressao regular, nao glob.
# O simplecov junta o mapa dos workers no fim. Grave logo antes de rodar o
# mutant e sem mudar codigo no meio: o mapa aponta linhas, e linha que mudou de
# lugar perde os specs dela.
set -e
D=$(dirname "$0")
W=$(cd "$D/../../.." && pwd)
mkdir -p "$W/tmp/mutant"
rm -rf "$W/coverage"
ini=$(date +%s)
DB=sapos_test "$D/dx.sh" "env -u SKIP_COVERAGE COVERAGE_TRACK_TESTS=1 \
  PARALLEL_TESTS_EXECUTABLE='sh .claude/skills/suite-mariadb/por_worker.sh bundle exec rspec' \
  bundle exec parallel_rspec -n ${N:-24} --serialize-stdout --combine-stderr --exclude-pattern '^spec/features/' spec" \
  > "$W/tmp/mutant/gravar_mapa.log" 2>&1 < /dev/null || true
echo "parede: $(( $(date +%s) - ini )) s"
grep -E "^[0-9]+ examples, " "$W/tmp/mutant/gravar_mapa.log" | tail -1
python3 -I -c 'import json, sys; c = json.load(open(sys.argv[1]))["contexts"]; print(f"mapa: {len(c)} exemplos")' \
  "$W/coverage/coverage.json"
