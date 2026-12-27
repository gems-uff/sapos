---
name: teste-de-mutacao
description: Mede, com o mutant, se os specs percebem mudança de comportamento — nos métodos que um ramo alterou ou numa campanha sobre uma área do sistema. Use ao cobrir regra de negócio alterada em modelo, helper ou lib, ao triar mutante sobrevivente, ou quando o mantenedor pedir uma campanha de mutação.
---

# Teste de mutação

O mutant altera um método (troca operador, apaga linha, troca valor, troca o
corpo por `raise`), roda os specs que cobrem o método e conta o **sobrevivente**:
a mudança de comportamento que nenhum spec percebe. A configuração e os modos de
seleção estão comentados em `config/mutant.yml`.

Ele automatiza a sabotagem que a `safe-refactor` (passo 4) e a `revisar-pr`
(passo 5) pedem, e a complementa sem substituí-la. Fica com a sabotagem à mão:

- o que não está no corpo de um `def`: `validates`, `scope`, associação, view,
  template Liquid, SQL dentro de string, configuração;
- a versão anterior de verdade — upgrade de gem, reversão de uma parte do PR. O
  mutant gera mutantes artificiais, nunca o código que existiu;
- o motivo da falha. O mutant conta como morto o mutante que derrubou qualquer
  spec, pelo motivo que for.

A porcentagem de mortos não é meta: ela mistura lacuna real com spec que a
seleção não achou, código morto e estilo, e como meta empurra a escrever spec
para código que devia sair.

## Nos métodos de um ramo

1. **Rodar.** A partir do checkout, com o ramo em dia com a `main`:

   ```bash
   bundle exec mutant run --jobs 1 --since main 'Classe*'
   ```

   `--since` restringe aos métodos que o ramo mudou; `'Classe#metodo'` mira um
   só. Em SQLite, `--jobs 1`: os workers dividiriam o mesmo arquivo. Em MariaDB
   local (skill `suite-mariadb`), o `spec/mutant/hooks.rb` dá a cada worker o seu
   `sapos_testN`, e os bancos precisam existir. Um método leva de segundos a
   poucos minutos.
2. **Classificar cada sobrevivente** em uma de quatro classes:
   - **equivalente**: o diff só tira um `self.` ou troca o nome da classe por
     `self.` — mesmo comportamento;
   - **idiomático**: forma mais estrita do mesmo código (`send` →
     `public_send`, `match` → `match?`, `h[k]` → `h.fetch(k)`) — sugestão de
     refatoração, não lacuna;
   - **não exercitado**: sobrevive o mutante que troca o corpo inteiro por
     `raise` — nenhum spec selecionado chama o método;
   - **semântico**: o resto.

   Com muitos, o `classificar.py` desta pasta faz a separação a partir de
   `.mutant/results`.
3. **Confirmar pela cobertura antes de escrever spec.** A seleção padrão
   (`expression`) só roda os specs cujo `describe` nomeia a constante ou o
   método; o spec de request e o de outra classe ficam de fora, e o método que
   só eles cobrem parece sem teste. Tenha um mapa e repita com
   `--selection context_map` (ver "Mapa de cobertura"). Vale o que sobrevive
   aqui.
4. **Resolver cada semântico confirmado:**
   - lacuna de teste: um spec que o mata, medido pelo mutant antes e depois
     (`'Classe#metodo'`);
   - defeito: skill `provar-candidato`, e a reprodução segue o `AGENTS.md`;
   - código morto ou redundante: issue (Type `Task`), sem spec;
   - equivalente que o classificador não pegou: a justificativa vai no corpo
     do commit ou no PR.

**Pronto quando** cada sobrevivente semântico dos métodos alterados está morto
por um spec ou justificado por escrito.

## Mapa de cobertura

O `--selection context_map` lê o `coverage/coverage.json` com a seção
`contexts`: que exemplo executou que linha. O mapa aponta linhas, e a linha que
mudou de lugar perde os specs dela. Baixe o que o CI publica da `main`; grave um
quando o da `main` não servir.

### Baixar o da `main`

Na raiz do checkout em que o mutant vai rodar:

```bash
id=$(gh api 'repos/{owner}/{repo}/actions/artifacts?name=coverage-context-map&per_page=100' \
  --jq '[.artifacts[] | select(.expired == false and .workflow_run.head_branch == "main"
      and .workflow_run.head_repository_id == .workflow_run.repository_id)][0].workflow_run.id // empty') &&
rm -f coverage/coverage.json &&
gh run download "${id:?sem mapa publicado da main}" -n coverage-context-map -D coverage &&
jq --arg r "$PWD" '.meta.root = $r' coverage/coverage.json > coverage/coverage.json.tmp &&
mv coverage/coverage.json.tmp coverage/coverage.json
```

O artefato existe quando os testes da rodada passaram, mesmo que outro job dela
tenha falhado. O `jq` é obrigatório: o mapa traz em `meta.root` a pasta do runner
do CI, e com ela o mutant não acha arquivo nenhum e cai, sem avisar, na seleção
por expressão.

Ele não serve ao método cujas linhas mudaram depois do commit dele
(`jq -r .meta.commit coverage/coverage.json`), caso do método revisado num ramo,
e não conhece o spec novo do ramo. O erro é para o lado seguro, sobrevivente a
mais: na revisão de ramo, a seleção por expressão continua sendo o primeiro
passo, e o mapa que confirma é o gravado no ramo.

### Gravar

Com a suíte sem os feature specs, logo antes de rodar o mutant e sem mudar código
no meio:

```bash
COVERAGE_TRACK_TESTS=1 PARALLEL_TESTS_EXECUTABLE='bundle exec rspec' \
  bundle exec parallel_rspec -n 4 --exclude-pattern '^spec/features/' spec
bundle exec mutant run --jobs 1 --selection context_map 'Classe#metodo'
```

Em SQLite, cada worker do `parallel_rspec` usa o seu `db/testN.sqlite3`
(`bundle exec rake "parallel:load_schema[4]"` uma vez); o
`PARALLEL_TESTS_EXECUTABLE` é o da `safe-refactor`. O `--exclude-pattern` do
`parallel_rspec` é expressão regular, não glob.

## Armadilhas

- **Feature spec selecionado dá placar falso.** Sem navegador ele falha com o
  código intacto, e o mutant conta todo mutante do subject como morto. O
  `config/mutant.yml` os exclui; quem mexer na integração mantém a exclusão.
- **O `describe` decide a seleção por expressão.** `describe Classe, "#metodo"`
  vira a expressão `Classe#metodo`, e o mutant passa a usar só aquele arquivo
  para o método, ignorando os outros specs da classe. Spec escrito para matar
  mutante descreve o comportamento em texto, sem começar por `#`.
- **Controle lento.** Quando o código intacto estoura o tempo por mutante
  (`mutation.timeout`), os mortos continuam valendo e parte dos vivos vira
  timeout. Acontece na seleção pela cobertura em método muito usado, que
  escolhe centenas de specs.
- **Exemplos do mesmo `it` são um só na seleção pela cobertura.** O mapa
  identifica o exemplo pelo arquivo e pela linha do `it`, e os exemplos de um
  shared example ou de um laço dividem esse endereço: o mutante de um método
  que um deles executa roda todos. Quando a soma passa do tempo por mutante, o
  controle estoura e o sobrevivente vira timeout, inclusive o equivalente.
  `mutant environment show --selection context_map 'Classe#metodo'` mostra
  quantos specs o método seleciona. O conserto é do spec: o `it` do shared
  example recebe `caller: caller` e passa a ter o endereço da linha que o
  inclui, e o exemplo que sozinho passa do tempo é dividido, uma inclusão por
  linha (`spec/support/http_matrix.rb` faz os dois).
- **A montagem conta como cobertura.** O mapa atribui ao exemplo o que o `before`
  executa: conjunto de dados que cria quase todo modelo põe na seleção de cada
  método deles todos os exemplos que o montam. Envolva a montagem em
  `CoverageMapPause.pause` (`spec/support/coverage_map_pause.rb`), que a tira do
  mapa. Mutante que só a montagem quebraria passa a aparecer vivo: na triagem,
  rode um exemplo que a use antes de chamar o sobrevivente de lacuna.
- **O mutant guarda só as 100 sessões mais recentes** em `.mutant/results` e
  apaga as antigas a cada rodada. Para juntar mais que isso, copie as sessões
  depois de cada rodada (o `lote.sh` copia).

## Campanha

Varredura de uma área inteira, em contêiner, a pedido do mantenedor:
procedimento, scripts, ensaio e prova em [`campanha.md`](campanha.md). Leia-o
também quando o resultado de um mutante mudar de uma rodada para outra.
