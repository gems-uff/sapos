#!/bin/bash
# Ambiente da campanha em conteineres (Docker, com ou sem root):
#   ambiente.sh subir   MariaDB da serie de producao, com o config/mariadb/server.cnf
#                       versionado e os dados em tmpfs, e Ruby com o checkout em /app;
#                       cria e carrega os bancos sapos_test, sapos_test2 ... sapos_test$BANCOS
#   ambiente.sh descer  remove os conteineres; os bancos (tmpfs) somem, as imagens e as
#                       gems (volume mutant-bundle) ficam
#
# Rode de um clone, nao de uma worktree: o .git da worktree aponta para um caminho
# que o conteiner nao enxerga, e o --since do mutant para de funcionar.
#
# Variaveis: BANCOS (um por worker, do mutant ou do gravar_mapa.sh; padrao, as CPUs
# do Docker mais 2), CPUS e MEMORIA (teto do conteiner Ruby, para deixar folga numa
# maquina dividida; padrao, sem teto), MARIADB e RUBY (versoes das imagens). Confira
# as duas versoes contra a producao e o .ruby-version antes de subir.
set -e
W=$(cd "$(dirname "$0")/../../.." && pwd)
BANCOS=${BANCOS:-$(( $(docker info --format "{{.NCPU}}") + 2 ))}
MARIADB=${MARIADB:-11.8.10}
RUBY=${RUBY:-$(cat "$W/.ruby-version" 2>/dev/null | sed 's/^ruby-//')}

descer() { docker rm -f mutant-db mutant-app >/dev/null 2>&1 || true; }

case "$1" in
  descer) descer; echo "conteineres removidos" ;;
  subir)
    descer
    docker network inspect mutant >/dev/null 2>&1 || docker network create mutant >/dev/null
    docker run -d --name mutant-db --network mutant -e MARIADB_ROOT_PASSWORD=root \
      -v "$W/config/mariadb/server.cnf:/etc/mysql/conf.d/zz-sapos.cnf:ro" \
      --tmpfs /var/lib/mysql:rw,size=8g --memory 12g "mariadb:$MARIADB" >/dev/null
    # --init: sem ele o PID 1 (sleep) nao recolhe processo morto, e espera por
    # `kill -0` num zumbi nunca termina.
    docker run -d --init --name mutant-app --network mutant -v "$W:/app" -w /app \
      -v mutant-bundle:/usr/local/bundle -e BUNDLE_WITHOUT="" -e RAILS_ENV=test -e SKIP_COVERAGE=1 \
      -e SECRET_KEY_BASE=chave_falsa_apenas_para_a_suite \
      ${CPUS:+--cpus "$CPUS"} ${MEMORIA:+--memory "$MEMORIA"} "ruby:$RUBY" sleep infinity >/dev/null
    docker exec mutant-app bash -c 'git config --global --add safe.directory /app
      gem install bundler -v "$(tail -1 Gemfile.lock | tr -d " ")" --no-document >/dev/null
      cp -n config/database.yml.example config/database.yml
      bundle install -j8 --quiet'
    until docker exec mutant-db mariadb -uroot -proot -e "select 1" >/dev/null 2>&1; do sleep 1; done
    for n in "" $(seq 2 "$BANCOS"); do
      docker exec mutant-db mariadb -uroot -proot -e \
        "CREATE DATABASE IF NOT EXISTS sapos_test$n CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
    done
    DB=sapos_test "$(dirname "$0")/dx.sh" "bundle exec rails db:schema:load" >/dev/null
    # Os demais bancos recebem o esquema do primeiro: carregar um por um pelo Rails
    # custaria uma subida do Rails por banco.
    docker exec mutant-db sh -c "mariadb-dump -uroot -proot --no-data sapos_test > /tmp/esquema.sql
      mariadb-dump -uroot -proot sapos_test schema_migrations ar_internal_metadata > /tmp/versoes.sql
      for n in \$(seq 2 $BANCOS); do
        mariadb -uroot -proot sapos_test\$n < /tmp/esquema.sql; mariadb -uroot -proot sapos_test\$n < /tmp/versoes.sql
      done"
    docker exec mutant-db mariadb -uroot -proot -N -e "SELECT COUNT(*) AS bancos, MIN(n) AS tabelas_min, MAX(n) AS tabelas_max
      FROM (SELECT table_schema, COUNT(*) n FROM information_schema.tables
            WHERE table_schema LIKE 'sapos_test%' GROUP BY 1) t"
    ;;
  *) echo "uso: ambiente.sh subir|descer" >&2; exit 1 ;;
esac
