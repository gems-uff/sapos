#!/bin/sh
# Roda um comando no conteiner Ruby do ambiente.sh, com o banco escolhido em DB
# (sapos_test por padrao).
#
# O DatabaseCleaner recusa truncar banco cujo host nao e local, e aqui o host e o
# conteiner do MariaDB: daí o DATABASE_CLEANER_ALLOW_REMOTE_DATABASE_URL. O
# spec/mutant/hooks.rb so reescreve a URL que termina em /sapos_test?, entao uma
# rodada num banco avulso (DB=sapos_test27) precisa de --jobs 1.
DB=${DB:-sapos_test}
exec docker exec -e DATABASE_URL="mysql2://root:root@mutant-db:3306/$DB?encoding=utf8mb4&collation=utf8mb4_unicode_ci" \
  -e DATABASE_CLEANER_ALLOW_REMOTE_DATABASE_URL=true mutant-app bash -c "$*"
