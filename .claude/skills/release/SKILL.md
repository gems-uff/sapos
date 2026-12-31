---
name: release
description: Integra na main o ramo de uma issue pronta e fecha a issue; e, quando o mantenedor decide soltar a versão, homologa a main e lança o que se acumulou nela — tag anotada, label nas issues, release publicada. Use ao terminar uma issue, ao lançar versão, ou para conferir como as releases anteriores foram feitas. Integrar exige push na main; lançar é do mantenedor.
---

# Integrar e lançar

**Pré-condições.** Integrar: quem tem push na `main`. Lançar: o mantenedor,
mais as pré-condições da skill `homologacao`, que o lançamento percorre.

Se a instalação mantém parâmetros locais para esta skill (o contexto da sessão
aponta onde), leia-os antes de começar.

Duas sequências, em momentos diferentes:

1. **Integrar**, ao fim de cada issue: verde na suíte local e no CI, o ramo
   entra na `main` e a issue fecha. Fechada, ninguém a pesca para trabalhar no
   que já está pronto.
2. **Lançar**, quando o mantenedor decide: homologa-se a `main` e, se estiver
   tudo certo, a versão leva o que entrou nela desde a última tag. Issue
   terminada não força release — uma Task que não muda a aplicação, por
   exemplo, entra na `main` e espera a próxima versão. A exceção é a correção
   de vulnerabilidade: o lançamento vem logo depois do merge dela.

O deploy em produção **é do mantenedor**; o último passo do lançamento é avisá-lo
de que a tag está pronta, e nada fica depois desse aviso.

Chega-se aqui pelo caminho da `revisar-pr`, que também descreve as saídas em que
o ramo **não** entra.

## Integrar na main

### Pré-requisitos

Não comece sem isto:

- Suíte completa verde no ramo (`bundle exec rspec`, ~12 min) e CI verde na ponta.
- `main` sincronizada com `origin/main`: `git rev-list --left-right --count origin/main...main` → `0 0`.
- **Árvore de trabalho limpa: `git status --short` vazio.** Se houver qualquer
  coisa não commitada, **pare e avise o mantenedor antes do merge** — mostrando o
  quê, e perguntando se entra agora ou fica para depois. A decisão é dele; o que
  não pode é ele descobrir depois, quando entrar já custa outro ciclo.

  Isso vale inclusive para o que o próprio agente escreveu durante o ciclo:
  anotação em skill, roteiro, script de sonda. Ter avisado no meio do caminho, ao
  criar o arquivo, **não conta** — o aviso tem que estar aqui, junto da decisão
  de integrar. É por esse caminho que anotação de skill fica de fora da issue que
  a produziu.

A homologação **não** é pré-requisito daqui: ela roda sobre a `main`, no
lançamento. Se a mudança toca o que a suíte não alcança (tela, PDF, planilha,
e-mail, MariaDB), deixe na issue, antes de fechá-la, o que a homologação precisa
exercitar — é de lá que o lançamento tira o roteiro.

### Merge na main, fast-forward

```bash
git checkout main
git merge --ff-only <ramo>
git push origin main
```

O `--ff-only` é proposital: pelo modelo de ramos (`CONTRIBUTING.md`), o ramo
já mergeou a `main` nele antes do PR, então o merge **tem** que ser
fast-forward. Se o git recusar, não force nem faça merge commit — o ramo está
desatualizado e precisa integrar a `main` primeiro, com a suíte rodada de novo.

Nem toda issue passa por PR; quando o mantenedor dispensa, o merge é direto.

**Quando o mantenedor trabalha direto na `main`** (exceção do `AGENTS.md`),
não há ramo: integrar é o commit na `main`, e a issue fecha quando ele entra —
sem label ainda, o que diz que ela caminha para a release. Os pré-requisitos
de sincronia e o `--ff-only` não se aplicam, e o push sai quando ele decide.
Não há homologação da `main` local: qualquer ramo só se homologa depois do
push.

### Feche a issue e apague o ramo

```bash
gh issue close <N> --reason completed
git push origin --delete <ramo>
git branch -d <ramo>
```

- Fechamento é `completed`, sem comentário de encerramento — é o padrão do
  repositório.
- **Issue entregue em parte continua aberta**, com um comentário dizendo o que
  ficou de fora. Sem o comentário, quem vier depois não distingue entrega
  parcial de esquecimento.
- **Não rotule agora.** O label é o da versão em que a issue sai, e essa versão
  ainda não existe; quem rotula é o lançamento, que acha a issue pelos commits.
- Depois do fast-forward o ramo aponta para um commit que a `main` já contém,
  então apagá-lo não perde nada.

## Lançar a versão

### 1. Levante o que sai na release

```bash
git log --oneline <tag_anterior>..main
git log <tag_anterior>..main --format='%h %s%n%b' | grep -iE '#[0-9]+' | sort -u
```

Separe as issues **atendidas** das apenas **citadas**. Um commit que diz "isso
fica para issue própria (#626)" não atende a #626 — mencionar não é entregar. As
atendidas, em geral, já estão fechadas desde a integração; continuam valendo
para o label.

Trabalho de vulnerabilidade **não tem issue** (ver `AGENTS.md`): vai aparecer
como commits sem referência. Isso é esperado, e o passo 6 diz como descrevê-lo.

### 2. Homologue a main

Skill `homologacao`, com a última tag como lado "antes" e a `main` como lado
"depois". O roteiro sai do passo 1: o que cada issue atendida pede para
exercitar, anotado nela ao fechar, mais o que o diff toca e a suíte não alcança.

- **Passada de escrita em staging**, quando houver caminho de escrita, PDF,
  planilha ou e-mail envolvido — a captura da homologação é só leitura, e prova
  que as telas continuam iguais, não que salvar continua funcionando. Ela é parte
  da rodada de homologação (ver a seção "Passada de escrita" naquela skill) e
  **não depende de pedido do mantenedor**: seguir sem ela é seguir sem
  homologação. O que continua sendo dele é o juízo sobre o que mais exercitar à
  mão, não a execução.
- **Divergência para o lançamento.** A issue que a causou já está fechada:
  reabra-a (ou abra uma, se a causa não for de issue nenhuma), conserte num
  ramo pelo ciclo normal e homologue de novo depois que ele entrar na `main`.

### 3. O número da versão

O número é `MAIOR.MENOR.CORREÇÃO` sobre a última tag
(`git tag -l --sort=-v:refname | head -3`), e o nível sai do que a versão
entrega a quem usa:

- **MAIOR** (`7.15.20` → `8.0.0`): sai feature grande, do porte de um módulo
  novo.
- **MENOR** (`7.15.20` → `7.16.0`): sai feature.
- **CORREÇÃO** (`7.15.20` → `7.15.21`): sai conserto. Conta como conserto o
  acréscimo pequeno dentro de uma função que já existe (a opção de mês numa
  busca, por exemplo), a atualização de dependência e a Task.

O número não mede o trabalho de atualizar: migration que altera dado ou passo
manual vão no corpo da release, não no número. Olhe o conteúdo de cada issue
atendida, não só o Type dela.

Proponha o número ao mantenedor com a issue que definiu o nível, e **peça
confirmação antes de criar a tag**: quem define é ele.

### 4. Tag anotada

```bash
git tag -a 7.15.21 -m "7.15.21"
git push origin 7.15.21
```

Sempre anotada (`-a`), nunca leve. A mensagem é o próprio número da versão.

A tag não é decorativa: `config/environment.rb:12` deriva `APP_VERSION` de
`git describe --tag --always` **no boot da aplicação**, então é ela que aparece
no rodapé.

#### Mover uma tag: o rodapé passa a mentir a favor

Versão que ainda não foi para produção pode ter a tag movida em vez de virar
versão nova — apaga local e remota, recria anotada, empurra. O que isso cria é
uma armadilha silenciosa no deploy.

**Quem faz o deploy precisa buscar a tag movida antes**, com
`git fetch --tags --force` (ou `git fetch origin +refs/tags/<versão>:refs/tags/<versão>`).
Um `git fetch --tags` comum **não** atualiza tag que já existe localmente.

Sem isso, o checkout de destino continua na tag antiga — e, porque o
`git describe` roda lá, sobre as refs de lá, **o rodapé exibe a versão nova
enquanto a aplicação serve o código velho**. É pior do que rodapé errado: o
sinal em que se confia para conferir o deploy passa a confirmar o engano.

Confira o deploy por **comportamento**, não por rodapé: só uma medida que separe
a versão nova da anterior denuncia o checkout velho — a skill `homologacao`
serve para isso.

### 5. Label nas issues

```bash
gh label create 7.15.21 --color 0e8a16 --repo gems-uff/sapos
gh issue edit <N> --add-label 7.15.21
```

- Cor `0e8a16` para todo label de versão — é o que dá o verde uniforme na lista.
- **Crie o label mesmo que a versão não atenda issue nenhuma.** Assim a existência
  do label não depende do conteúdo da versão, e não há como confundir "não tinha
  issue" com "esqueci de criar" ao olhar a lista depois. O link do corpo da
  release (passo 6) resolve para uma consulta vazia, que é o resultado correto.
- **Confira a lista com `--limit` folgado.** O repositório passa de 200 labels, e
  o padrão do `gh label list` trunca — uma varredura truncada some justamente com
  os labels mais recentes e faz parecer que ninguém rotula há várias versões.
- **Toda issue atendida leva o label, fechada ou aberta.** Fechada é o caso
  comum: fechou ao entrar na `main`. Aberta é a entrega parcial — o label diz
  "saiu nesta versão", não "acabou". O `gh issue edit --add-label` funciona em
  issue fechada; sem o label, a consulta da release não a mostra.

### 6. Release no GitHub

```bash
gh api repos/gems-uff/sapos/releases \
  -f tag_name=7.15.21 \
  -f name='' \
  -f body='Issues atendidas: https://github.com/gems-uff/sapos/issues?q=label%3A7.15.21' \
  -F draft=false -F prerelease=false
```

O nome é **vazio** — o GitHub exibe a tag. Por isso a chamada é pela API: o
`gh release create` quer título.

O corpo aponta para a consulta do label, e não para uma lista escrita à mão, que
envelhece. Repare no `%3A` — é o `:` de `label:7.15.21` codificado.

**Quando a versão traz trabalho sem issue** (o caso das vulnerabilidades),
descreva em prosa antes do link e troque o rótulo dele:

```
Atualização de <gem> de <versão> para <versão>.

Demais issues atendidas: https://github.com/gems-uff/sapos/issues?q=label%3A7.15.21
```

Sem isso, a release diz "issues atendidas" sobre uma versão cuja mudança
principal não está em issue nenhuma.

**Vulnerabilidade abre o corpo com o pedido de atualização:**

```
Esta versão traz correções de segurança: atualize assim que possível.

Atualização de <gem> de <versão> para <versão>.

Demais issues atendidas: https://github.com/gems-uff/sapos/issues?q=label%3A7.15.21
```

Sem a primeira linha, quem roda outra instalação lê uma mudança comum e não
tem pressa — o SAPOS é aplicação, não gem, e nenhum alerta automático avisa
ninguém. O resto é genérico: a gem (de → para) ou o assunto do commit, **sem
citar CVE nem descrever o ataque**. Advisory só existe para relato de fora
(`SECURITY.md`); a correção que nós mesmos achamos não ganha um.

### 7. Confira

```bash
gh release list --limit 3          # a nova deve aparecer como Latest
gh issue list --label 7.15.21 --state all
gh issue list --label 7.15.21 --state open
```

**Cada linha da última consulta precisa de um comentário na própria issue dizendo
o que ficou de fora.** Rotulada e aberta é o estado legítimo da entrega parcial,
e sem o comentário ele é indistinguível do esquecimento: quem vier depois lê o
label como "saiu" e o aberto como "falta", sem meio de decidir qual dos dois
vale. Quem paga é quem pesca a issue para trabalhar e descobre no meio do
caminho que já estava pronta.

**Confira também o lado que nenhum label denuncia:** issue atendida pela versão
que não recebeu rótulo nenhum. A separação entre issues atendidas e apenas
citadas, feita no passo 1, é o gabarito — cada issue atendida ali tem que
aparecer na consulta por label.

Se a release fecha alerta do Dependabot, ele só re-varre o ramo padrão — o
quadro de alertas leva alguns minutos para refletir o push. Não conclua que o
alerta ficou aberto antes disso.

### 8. Avise o mantenedor de que a tag está pronta para o deploy

É o último passo, e é uma mensagem, não uma ação no repositório. Ela diz:

- **A tag a passar no deploy**, pelo número. Versão errada no rodapé de
  produção costuma ser a tag passada no deploy, não o servidor de aplicação.
- Se a tag foi **movida** (passo 4), que o destino precisa de
  `git fetch --tags --force` antes, senão o rodapé mente a favor.
- **Como conferir o deploy por comportamento**, e não só pelo rodapé: a medida
  que separa esta versão da anterior, tirada da homologação.

O deploy e a conferência são do mantenedor. A skill termina aqui; não há seção
"depois da release" porque o que ficasse ali não seria executado.
