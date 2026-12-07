#!/usr/bin/env bash
# Aplica ao MariaDB de servico do job a configuracao de producao
# (config/mariadb/server.cnf) e confere, variavel por variavel, que ela pegou.
#
# uso: mariadb-server-config.sh CONTEINER
#
# O servico do GitHub Actions sobe antes do checkout e nao recebe comando, entao
# o arquivo nao pode ser montado: ele e copiado para o conf.d, que o my.cnf da
# imagem inclui, e o servidor e reiniciado. A conferencia derruba o job se uma
# variavel nao casar: um nome que a versao da imagem nao conhece seria ignorado
# calado, e o CI voltaria a rodar com o padrao.
set -euo pipefail

conteiner=$1
cnf="$(dirname "$0")/../../config/mariadb/server.cnf"
cliente=(--skip-ssl -h 127.0.0.1 -u root -proot)

docker cp "$cnf" "$conteiner":/etc/mysql/conf.d/zz-sapos-server.cnf
docker restart "$conteiner" >/dev/null
for _ in $(seq 1 60); do
  mysqladmin "${cliente[@]}" ping >/dev/null 2>&1 && break
  sleep 1
done

# Valor como o servidor o devolve: sufixo K/M/G em bytes; lista em ordem.
normaliza() {
  local v=$1
  case $v in
    *[0-9]K) echo $(( ${v%K} * 1024 )) ;;
    *[0-9]M) echo $(( ${v%M} * 1024 * 1024 )) ;;
    *[0-9]G) echo $(( ${v%G} * 1024 * 1024 * 1024 )) ;;
    *) tr ',' '\n' <<<"$v" | sort | paste -sd, - ;;
  esac
}

falhou=0
while IFS='=' read -r nome valor; do
  nome=$(tr -d '[:space:]' <<<"$nome" | tr '-' '_')
  valor=$(tr -d '[:space:]' <<<"$valor")
  esperado=$(normaliza "$valor")
  obtido=$(normaliza "$(mysql "${cliente[@]}" -N -B -e "SELECT @@GLOBAL.$nome")")
  if [ "$esperado" = "$obtido" ]; then
    echo "ok   $nome = $obtido"
  else
    echo "ERRO $nome: esperado $esperado, servidor tem $obtido"
    falhou=1
  fi
done < <(grep -E '^[a-z_-]+[[:space:]]*=' "$cnf")
exit $falhou
