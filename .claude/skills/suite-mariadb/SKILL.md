---
name: suite-mariadb
description: Sobe um MariaDB local fiel ao de produção e roda a suíte contra ele, em vez do SQLite. Use ao mexer em consulta SQL, validação de unicidade, ordenação, migration ou qualquer coisa cujo comportamento dependa do banco.
---

# Suíte contra MariaDB local

Se a instalação mantém parâmetros locais para esta skill (o contexto da sessão
aponta onde), leia-os antes de começar.

A suíte roda em **SQLite**; produção roda em **MariaDB**. Não é só diferença de
conexão — a semântica muda:

- A collation de produção é *case-insensitive* **e** *accent-insensitive*. Num
  sistema em português isso altera validação de unicidade, `ORDER BY` e `LIKE`.
  "José" e "jose" são o mesmo valor lá, e valores distintos no SQLite.
- `STRICT_TRANS_TABLES` rejeita o que o SQLite aceita calado (string maior que a
  coluna, tipo incompatível).
- DDL não é transacional no MariaDB.
- `Query.run_read_only_query` tem um ramo `Mysql2` que o SQLite nunca executa.

Esta skill monta um ambiente **fiel** e roda a suíte inteira nele. Complementa a
skill `homologacao`: lá se exercita uso real com dado real; aqui se exercita as
**asserções do projeto** sob a semântica do banco de verdade, e o resultado vai
para o CI.

## A configuração do servidor

O que o servidor muda e alcança a aplicação está versionado em
`config/mariadb/server.cnf`, que o CI aplica ao banco dos testes e a montagem
abaixo aplica ao local. Mudou no servidor, muda no arquivo. Para conferir, rode
no servidor:

```sql
SELECT @@version, @@sql_mode, @@lower_case_table_names;
SELECT DEFAULT_COLLATION_NAME FROM information_schema.SCHEMATA
  WHERE SCHEMA_NAME = DATABASE();
SELECT DISTINCT TABLE_COLLATION FROM information_schema.TABLES
  WHERE TABLE_SCHEMA = DATABASE();
```

**`lower_case_table_names` é um ponto cego do MariaDB no macOS.** No Linux
(o do servidor, em geral, e o do CI) o default é `0` — nomes de tabela
**case-sensitive**, então `SELECT * FROM USERS` não encontra a tabela `users`. No macOS o default é `2`
(case-insensitive), e uma consulta com o nome em caixa errada **passa local e
quebra em produção**. É uma variável que a instância efêmera **não** consegue
casar com produção quando a máquina é um Mac (o valor é fixado na inicialização e
depende do filesystem). Quem roda a suíte no Mac fica cego para esse eixo — é o
CI (Linux) que o exercita de verdade.

**A collation que vale é a materializada nas tabelas, não a declarada no
`config/database.yml`.** No SAPOS elas divergem: o arquivo declara
`utf8mb4_unicode_520_ci` e as tabelas usam `utf8mb4_unicode_ci`. A chave do
arquivo só age no `db:create`, então seguir o arquivo produz um ambiente que
diverge de produção exatamente na dimensão que se quer medir — e as falhas de
collation resultantes pareceriam diferença SQLite/MariaDB, quando seriam
artefato do setup.

Case igualmente a versão: instale a mesma série do servidor, não a mais recente.

## Montagem

Instância **efêmera**, com diretório e porta próprios. Nada de `brew services`:
não há motivo para um banco de teste subir no login da máquina.

```bash
S=<série do servidor>                 # a mesma do servidor, não a mais recente
M=/opt/homebrew/opt/mariadb@$S
D=<datadir local>                     # fora do repositório; reusável

brew install mariadb@$S
mkdir -p $D/data
$M/bin/mariadb-install-db --datadir=$D/data --basedir=$M \
  --auth-root-authentication-method=normal

# de dentro do checkout; o --defaults-extra-file tem de ser o primeiro argumento
$M/bin/mariadbd-safe --defaults-extra-file=$PWD/config/mariadb/server.cnf \
  --datadir=$D/data --basedir=$M \
  --port=3307 --socket=$D/mysql.sock --pid-file=$D/mysql.pid \
  --bind-address=127.0.0.1 \
  > $D/mysqld.log 2>&1 &

$M/bin/mysql --socket=$D/mysql.sock -u root \
  -e "CREATE DATABASE sapos_test CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
```

A gem `mysql2` está no grupo `production` do Gemfile e o `.bundle/config` local
costuma trazer `BUNDLE_WITHOUT: production`, então ela nem chega a ser instalada:

```bash
bundle config set --local without ''
bundle install
```

`.bundle` é gitignored, então isso não vaza para o repositório.

## Execução

**Não edite `config/database.yml`.** O bloco `test` dele é o SQLite das outras
rodadas, e um bloco MariaDB esquecido ali faria toda rodada seguinte trocar de
banco sem aviso. Use `DATABASE_URL`, que o Rails sobrepõe e que morre com o
shell:

```bash
export DATABASE_URL="mysql2://root@127.0.0.1:3307/sapos_test?encoding=utf8mb4&collation=utf8mb4_unicode_ci"

RAILS_ENV=test bundle exec rails db:schema:load
SKIP_COVERAGE=1 bundle exec rspec
```

Confira que o ambiente ficou fiel antes de confiar no resultado — número de
tabelas e collation única devem bater com produção:

```sql
SELECT COUNT(*), COUNT(DISTINCT TABLE_COLLATION), MIN(TABLE_COLLATION)
  FROM information_schema.TABLES WHERE TABLE_SCHEMA='sapos_test';
```

### Em paralelo

Vale o procedimento da skill `safe-refactor` ("Em paralelo"), com uma diferença:
o `DATABASE_URL` traz o nome do banco, prevalece sobre o `database:` do YAML, e
o `parallel_tests` o repassa igual a todos os workers. Sem ajuste, todos caem em
`sapos_test`, e a varredura de vazamento de um apaga o `before(:all)` do outro.
O `por_worker.sh`, nesta pasta, reescreve a URL para o banco do worker
(`sapos_test`, `sapos_test2`, ...) antes de executar o comando. Tudo que o
worker dispara herda a URL reescrita — o cliente próprio do
`Query.run_read_only_query` e a rake task de notificações, que é outro processo.

Pelo mesmo motivo o `rake parallel:load_schema` não serve aqui: carregaria todos
os esquemas em `sapos_test`. Crie e carregue cada banco pelo script:

```bash
P=.claude/skills/suite-mariadb/por_worker.sh
for n in "" 2; do
  $M/bin/mysql -h 127.0.0.1 -P 3307 -u root -e \
    "CREATE DATABASE IF NOT EXISTS sapos_test$n CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
  TEST_ENV_NUMBER=$n RAILS_ENV=test sh $P bundle exec rails db:schema:load
done

PARALLEL_TESTS_EXECUTABLE="sh $P bundle exec rspec" \
  bundle exec parallel_rspec -n 2 --serialize-stdout --combine-stderr --verbose-rerun-command \
  -o '--seed N --format documentation --format ParallelTests::RSpec::RuntimeLogger --out tmp/parallel_runtime_rspec.log' spec
```

Confira o esquema com a consulta acima trocando o filtro por
`TABLE_SCHEMA LIKE 'sapos_test%' GROUP BY TABLE_SCHEMA`: cada banco com o mesmo
número de tabelas e a mesma collation. A contagem de exemplos em MariaDB não é a
do SQLite — há exemplos que só existem num dos dois —, então o baseline serial
desta comparação é o serial em MariaDB.

## Como interpretar as falhas

Falha aqui **não é sinônimo de bug**. Há quatro categorias, e a diferença importa:

1. **Asserção que só vale no SQLite.** Exemplo típico: um spec afirmando
   unicidade *case-sensitive* quando a collation de produção é
   *case-insensitive*. O spec está errado, não o sistema — e, pior, ele afirma
   uma garantia que produção não oferece. Corrigir o spec **aumenta** a
   confiança.
2. **Bug real, que o SQLite escondia.** Tipicamente tipagem estrita ou dependência
   de ordenação. Vale issue.
3. **Artefato do setup.** Collation, `sql_mode` ou versão diferentes do servidor.
   Antes de concluir 1 ou 2, confirme que o ambiente está fiel.
4. **Cache de associação que o SQLite remendava.** Assinatura: passa rodando o
   exemplo sozinho, passa em SQLite na mesma seed, falha em MariaDB, e a falha
   muda com a ordem — tipicamente validação dizendo que não acha o registro
   que o exemplo acabou de criar. Mecanismo: objeto de `before(:all)` guarda
   uma associação carregada num exemplo anterior. No SQLite o rollback devolve
   os ids, o registro novo renasce com o id que o cache aponta e o erro se
   cancela; no MariaDB o `AUTO_INCREMENT` não volta, o cache aponta para linha
   inexistente e a validação recusa. Conserto: `objeto.associacao.reload`
   antes de criar no exemplo o que a validação vai ler. Não é diferença de
   banco nem instabilidade.

Suspeite da categoria 3 primeiro: é a mais fácil de causar sem perceber e a que
produz o diagnóstico mais enganoso.

## A instância pode já estar de pé — e o sandbox mente sobre isso

Antes de montar, veja se a instância de uma rodada anterior não continua viva. E
faça essa checagem **fora do sandbox**:

```bash
$M/bin/mysql -h 127.0.0.1 -P 3307 -u root -e "SELECT @@version, @@sql_mode;"
```

**Dentro do sandbox a pergunta não tem resposta.** Ele recusa tanto socket unix
quanto conexão TCP a 127.0.0.1, e as duas devolvem `ERROR 2002 (HY000) ... (1)`.
O `(1)` é "operation not permitted" — o sandbox negando, não o servidor
faltando. Trocar o socket por TCP não contorna: o erro é o mesmo. Fora do
sandbox a resposta distingue, e é só ali que ela vale: servidor desligado
devolve `(36)`, servidor de pé responde à consulta.

Vale para a instância inteira, não só para essa checagem — subir o `mysqld_safe`,
consultar, rodar a suíte e desligar tudo sai do sandbox.

Ler o `(1)` como "não está de pé" leva a "re-subir" um servidor vivo, e daí o log
denuncia o que de fato aconteceu:

```
[ERROR] mariadbd: Can't lock aria control file ... error: 35
[ERROR] InnoDB: Unable to lock ./ibdata1 error: 35
```

`error: 35` é **outro processo segurando o datadir**, não corrupção. Se nesse
caminho o socket e o pid file tiverem sido apagados, o servidor vivo não os
recria: reponha o pid file (`ps -eo pid,args | grep mariadbd`) e siga por TCP,
que é o que a `DATABASE_URL` usa de todo modo.

## Desmontagem

**Desmonte ao fim de cada rodada, não "quando lembrar".** A máquina de
desenvolvimento tem pouca memória, e um `mariadbd` esquecido fica semanas de pé
segurando ~50 MB sem que nada o denuncie.

```bash
# Shutdown limpo, que fecha o InnoDB direito. Matar o mariadbd no sinal nao
# serve: o mysqld_safe que o supervisiona o ressuscita.
$M/bin/mysqladmin -h 127.0.0.1 -P 3307 -u root shutdown

# Feature spec que estoura no meio deixa driver pendurado; varra depois da suite.
ps -eo pid,args | grep -E 'chromedriver|Chrome.*headless' | grep -v grep
```

O datadir (`$D`, ~200 MB) é **estado reusável, não lixo**:
mantê-lo poupa o `mysql_install_db` da próxima rodada e, com o servidor
desligado, não custa memória nenhuma. Apague só quando quiser o disco de volta ou
quando a fidelidade do ambiente estiver em dúvida.

`bundle config set --local without production` reverte o `without ''` da
montagem, mas isso desinstala a `mysql2` do caminho e a próxima rodada volta a
tropeçar nela. Se houver outra rodada à vista, deixe como está.
