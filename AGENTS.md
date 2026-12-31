# SAPOS — instruções para agentes

Sistema de gestão de pós-graduação. Produção roda em Apache+Passenger sobre
MariaDB; a suíte de testes roda em SQLite. Versões de Ruby, Rails e gems vêm do
`Gemfile` e do `Gemfile.lock` — não as reproduza aqui.

## Documentação existente

Antes de escrever procedimento novo, consulte a [wiki](https://github.com/gems-uff/sapos/wiki):

- Instalação para desenvolvimento: `Quick-install` e `Explained-Quick-install-for-development`
- Instalação para produção: `Explained-quick-install-for-production`
- Atualização de release: `Upgrading-to-a-new-release`

Referencie essas páginas em vez de duplicá-las. Se algo estiver desatualizado,
corrija na wiki.

**Mudança no código pede revisão da wiki e do `README.md`.** A wiki é outro
repositório (`gems-uff/sapos.wiki`): nenhum diff do código a denuncia e nenhum
teste a cobre, então a página desatualizada só aparece quando alguém a segue.
Antes de fechar a issue, confira o que a mudança alcança:

- o que o usuário vê ou faz (tela, campo, mensagem, papel, fluxo): o
  `Manual-do-SAPOS` e os manuais de seleção de alunos e de inscrição em
  disciplinas;
- instalação, atualização, dependência do sistema operacional, variável de
  ambiente, tarefa agendada: as páginas de instalação, a
  `Upgrading-to-a-new-release` e o `README.md`.

A revisão sai junto com o código, e a wiki é publicada quando a versão que
traz a mudança é lançada: página que descreve o que ainda não está em produção
engana quem a lê hoje.

## Convenções de trabalho

- Uma issue, um ramo `issue_NNN`, sempre baseado na `main`. Detalhes do ciclo em
  `CONTRIBUTING.md`. **O mantenedor é a exceção:** ele pode trabalhar direto
  na `main`, um commit por assunto, ou abrir ramo quando a issue pede; a
  escolha é dele, e não se propõe ramo a ele por pureza de escopo. Commit e
  push também são decisões separadas: o commit demarca a mudança, o push a
  publica, e quando publicar é com ele. Correção de vulnerabilidade só se
  publica quando o lançamento pode vir em seguida (ver a exceção abaixo).
- **O assunto do commit começa por `Issue #NNN: `**, com o número da issue do
  ramo. O GitHub transforma o número em link, e o assunto é o que aparece na
  lista de commits e no `git log --oneline`. Depois do prefixo sobram cerca de
  60 colunas: imperativo, sem ponto final, e o porquê no corpo. Commit que não
  pertence a issue nenhuma — convenção, skill, infraestrutura — vai sem prefixo.
- **Issue pronta entra na `main` e fecha; a release vem depois.** Verde na
  suíte local e no CI, o ramo entra na `main` e a issue fecha, para que ninguém
  a pegue de novo. A versão sai quando o mantenedor decide: homologa-se a `main`
  e, se estiver tudo certo, lança-se o que se acumulou nela. Issue terminada não
  força release. O label da versão é aplicado no lançamento, inclusive em issue
  já fechada (ver a skill `release`).
- **Cite a issue só pelo prefixo, sem `Fixes` nem `Closes`.** Essas palavras
  fecham a issue sozinhas quando o commit chega na `main`, e fechar é decisão de
  quem integra: issue entregue pela metade entra na `main` e continua aberta,
  com um comentário dizendo o que falta.
- **Exceção:** vulnerabilidade não ganha issue pública — enumerar o problema
  expõe o ataque antes da correção. Ramo direto da `main`, descrição genérica,
  e a release sai logo depois do merge, sem esperar as próximas issues. O
  relato de fora chega pelo canal privado do GitHub que o `SECURITY.md`
  descreve; se a política mudar, os dois mudam juntos.
- Critério de pronto: a suíte inteira verde. Rode **sem** `SKIP_COVERAGE=1`
  ao menos uma vez antes de fechar: é a configuração real da suíte, e o
  caminho do simplecov só é exercitado assim.
- **Os feature specs rodam em Firefox por padrão e em Chrome no CI.**
  `SELENIUM_BROWSER=chrome` troca localmente. O Firefox é o default porque faz
  a mesma suíte em menos da metade do tempo; o Chrome roda a cada push porque
  é o navegador da maioria dos usuários. O Firefox também tem CI, no
  `firefox.yml`, por disparo manual e toda segunda-feira sobre a `main`:
  dispare-o antes de integrar mudança que mexe no que o navegador executa.
  Vermelho num navegador só é sinal, não ruído — é para isso que os dois
  rodam. Na homologação (skill `homologacao`) o default é o Chrome, o único
  que expõe console e log de rede pelo WebDriver.
- **Verde numa ordem não é verde.** A ordem dos exemplos é sorteada. Ao
  investigar vermelho, anote a seed que o RSpec imprime — sem ela a falha é
  irreproduzível — e use `rspec --seed <n> --bisect`, que isola o exemplo
  culpado sozinho. O CI registra a seed no resumo do job. Lá a suíte roda em
  workers do `parallel_rspec` (4 por máquina, e o Chrome em três máquinas), e
  cada worker sorteia a ordem só sobre os seus arquivos: a seed sozinha não
  repete a ordem que falhou. O resumo transcreve o comando do worker que
  falhou; rode-o em serial, e o `--bisect` sobre ele.
- **Uma rodada de testes por vez sobre o mesmo banco de teste.** O
  `db/test.sqlite3` é um arquivo só, e duas rodadas simultâneas nele se
  travam: a suíte e um `/code-review` ou subagente que roda specs para
  conferir achados, ou duas suítes. `SQLite3::BusyException: database is
  locked` derruba exemplos ao acaso nas duas, e o revisor confirma ou
  descarta achado por uma falha que não vem do código. Não dispare a suíte
  enquanto um review roda; o review, sozinho, roda specs normalmente. Para
  rodar em paralelo, dê banco próprio à segunda rodada: `TEST_ENV_NUMBER=2`
  usa o `db/test2.sqlite3` (carregue-o antes com `RAILS_ENV=test
  TEST_ENV_NUMBER=2 rake db:schema:load`), ou uma worktree (abaixo).
- **Vermelho logo depois de trocar de ramo pode ser o banco de teste velho.** O
  `maintain_test_schema!` não recarrega o `db/test.sqlite3` quando a troca de
  ramo muda o esquema, então ele fica com as colunas do ramo anterior e o
  `spec/config/schema_dump_spec.rb` acusa uma divergência que não existe no
  código. `rm db/test.sqlite3 && RAILS_ENV=test rake db:schema:load` resolve. No
  CI não acontece: lá o banco nasce a cada job.
- **Prefira `before(:each)`: o rollback da transação limpa sozinho.** O
  `before(:all)` existe só para amortizar montagem cara entre muitos exemplos, e
  o ganho depende do tamanho do grupo — medido: em grupo de 6 exemplos não muda
  nada (0,78 s contra 0,79 s), em grupo de 69 corta pela metade (1,16 s contra
  2,36 s). Em grupo pequeno ele só traz fragilidade.
- **O que o `before(:all)` cria é commitado** e atravessaria a fronteira entre
  grupos, inclusive o que as factories criam por associação. Uma varredura ao fim
  de cada arquivo apaga o que sobrou, então **não escreva limpeza manual em
  `after(:all)`** — foi ela que errou em 90 arquivos (#643). A suíte falha no fim
  se algo escapar, `LEAK_AUDIT=1` diz de qual grupo veio, `LEAK_CHECK=warn`
  rebaixa a falha a aviso para investigar sem travar.
- **Envolver o contexto em transação parece o conserto e não é.** Passa inteira
  em SQLite e quebra sete exemplos em MariaDB: `Query#run_read_only_query` abre
  cliente próprio e a rake task de notificações é outro processo — nenhum dos
  dois enxerga dado não commitado. Por isso a varredura vem **depois** do grupo,
  não em transação em volta dele.
- **Não commite por conta própria.** Deixe a mudança pronta na árvore de
  trabalho, mostre o diff e o resultado da suíte, e espere o mantenedor revisar.
  Commit, tag e push são dele — inclusive nos passos de baby-step, onde é fácil
  achar que "um commit por gem" autoriza commitar sozinho. Vale também para
  ramo novo: crie só quando pedirem. Reescrever commit já publicado
  (`--amend`, `rebase`) exige force-push: pergunte antes de reescrever,
  dizendo isso, mesmo com autorização para mudar a mensagem.
- **Worktree mora ao lado do checkout, em `../sapos-<ramo>`** (sem ramo,
  `../sapos-<assunto>`): um lugar só, que o mantenedor acha sem perguntar, e
  fora das buscas recursivas do checkout. Ela nasce sem o que o git não
  versiona; antes da suíte, `cp config/database.yml.example
  config/database.yml`, `bundle install` (o `Gemfile.lock` dela pode não ser o
  do checkout — num ramo de dependência, nunca é) e `RAILS_ENV=test rake
  db:schema:load`. Ao terminar, `git worktree remove`: a
  `release` confere `git status`, nunca `git worktree list`, e a esquecida
  acumula.
- Documentação e comentário falam em **"mantenedor"**, não em nome próprio —
  o papel sobrevive a quem o exerce.
- **Antes de abrir issue, pesquise as existentes — inclusive as fechadas —**
  com o [issuefinder](https://github.com/gems-uff/issuefinder) sobre o rascunho
  da issue nova: `uv run --project ../issuefinder issuefinder query -f
  <rascunho>`, de dentro do checkout. Ele compara pelo sentido, entre português
  e inglês, e pelos tokens exatos (classe de erro, nome de método, caminho), e
  sincroniza as issues antes de responder. Fica num diretório irmão do
  checkout; se faltar, clone-o ali (`gh repo clone gems-uff/issuefinder
  ../issuefinder`). O ambiente e o modelo dele (cerca de 3 GB) ficam fora do
  checkout, então configurá-lo pede o aval de quem conduz a sessão; até lá,
  pesquise com `gh issue list --state all --search "<termo>"`, variando termos
  em português e inglês. Achando issue relacionada, leia também os commits que a fecharam
  (`git log --all --grep="<numero>"`). Não é só evitar duplicata: é ali que está o
  contexto que torna a issue nova útil — decisão de produto já tomada, tentativa
  revertida, correção que só alcançou parte do código.
- **Issue em que se trabalha tem dono no GitHub.** A que é aberta para trabalho
  já começado nasce atribuída a quem conduz a sessão (`gh issue create
  --assignee @me`); a que já existia é atribuída antes do primeiro commit (`gh
  issue edit <N> --add-assignee @me`). O dono é o único sinal que o colaborador
  vê: commit local, sem push, não aparece para ninguém, e a issue sem dono é a
  que alguém pega — o trabalho sai em dobro e o PR de quem não sabia volta
  recusado. Antes de pegar uma issue, confira o dono; a de outra pessoa não se
  pega sem combinar nela. Vale também para a correção sem issue pública que
  cobre uma issue aberta: atribua a issue que ela resolve. O dono vem com o
  conserto, não com o registro: a reprodução `pending` que acompanha a issue
  (ver adiante) é parte de registrar o defeito, e quem só a escreve deixa a
  issue sem dono, para quem for consertar.
- **Issue nasce com o campo Type preenchido:** `gh issue create --type Bug`, ou
  `gh issue edit <N> --type Feature` para corrigir depois. Os três valores em uso
  são `Bug` (o sistema faz mal o que já faz), `Feature` (capacidade nova ou
  mudança de comportamento pedida) e `Task` (dependência, infraestrutura,
  documentação, refatoração, teste). Na dúvida entre Bug e Feature, olhe o efeito
  sobre quem usa, não o tamanho do conserto: trabalho perdido, configuração
  existente ignorada, dado exposto a quem não devia e usuário sem saída são Bug —
  mesmo quando corrigir exige construir o que ainda não existe.
- **Defeito se conserta depois da reprodução.** Antes de mexer no código, o
  spec que reproduz o defeito entra e é visto falhando pelo motivo certo, com um
  controle que passa; só então vem o conserto, e o mesmo spec passa a ser a
  cobertura dele. Spec escrito depois do conserto não prova que falharia sem ele.
- **Reprodução de defeito: vermelha no PR devolvido, `pending` na issue.** Ao
  devolver um PR, a reprodução entra quebrando o ramo do autor — o vermelho é o
  alerta (ver a skill `revisar-pr`). Defeito que vira issue tem a reprodução na
  `main` com `pending: "issue #NNN"`: ela falha hoje sem deixar a suíte vermelha,
  e quando o conserto chega o RSpec acusa o pending que passou ("Expected pending
  … to fail") — é a hora de tirar a marca. O controle do cenário entra junto,
  **sem** `pending`: o pending aceita qualquer falha, inclusive cenário que nem
  monta, e só o controle verde prova que ele falha pela issue. Só entra assim
  reprodução determinística — pending instável vira vermelho no dia em que passa
  por acaso. A que depende de código fora da `main` (um PR aberto) fica no corpo
  da issue até o merge.
- **Type classifica o assunto; label diz a versão — não misture os dois.** O label
  temático foi aposentado quando o Type passou a existir: manter as duas
  taxonomias é mantê-las divergindo, e a que engana é justamente a que ninguém
  revisa. O único label que uma issue recebe é o da versão em que ela saiu,
  aplicado no lançamento.
- **Não afirme impacto em produção sem verificar com o mantenedor.** O repositório
  não diz quais funcionalidades estão em uso. Issue é pública e irreversível;
  descreva o que foi medido no código e pergunte o resto.
- **Tudo que é acessível pelo usuário conta como em uso.** Não condicione
  validação a "se essa tela for usada": não há tela dispensável, e a pergunta só
  serve para encolher o escopo do que se vai verificar.
- **Antes de guardar um fato, pergunte: outro agente, noutra máquina, com só o
  `git clone`, conseguiria?** Se sim, é convenção e vive versionada — **aqui**, ou
  na skill a que pertence. A memória local do Claude Code não atravessa máquina:
  guarde nela só o que morre com ela — caminho local, comportamento do sandbox,
  estado de uma sessão. Id de registro sintético em homologação, por exemplo, é
  versionado (`routes_aluno.txt`), não memória.
- **Não duplique na memória o que já está versionado.** As duas cópias divergem
  na primeira mudança, e a que engana é justamente a que ninguém revisa. Se o
  fato já está no repositório, a memória certa é nenhuma.
- **Quando um comando falhar por bloqueio de sandbox, tente novamente fora do
  sandbox.** Isso dispara a pergunta de permissão; o usuário decide se executa.
  Estes vão direto para fora, porque no sandbox do Claude Code falham — e
  alguns falham parecendo outra coisa:
  - **Feature specs, e portanto a suíte inteira.** O Selenium Manager não
    grava o cache do driver, e a rodada vira centenas de falhas de feature
    com "Operation not permitted", mais dezenas de request specs em cascata.
    O núcleo sem feature specs roda dentro.
  - **Git que reescreve arquivo em `.claude/skills/`, `.claude/hooks/` ou nos
    `settings` (`checkout`, `switch`, `merge`, `rebase`, `reset`, `stash`).**
    Essas pastas são somente leitura no sandbox, e o comando para pela
    metade ("unable to unlink ... Operation not permitted"): o arquivo fica
    na versão anterior e aparece como modificado. Para sair, fora do
    sandbox: `git checkout -- <arquivo>` e repita o comando. Editar esses
    arquivos pelo shell também falha.
  - **`gh` e `git push`**: o proxy do sandbox quebra o TLS ("failed to
    verify certificate").
  - **MariaDB local**: socket e porta são negados, e "servidor desligado"
    não se distingue de "sandbox negando" (skill `suite-mariadb`).
  - **`rubocop` sem cache**: "0 files inspected, no offenses" é o cache
    negado, não código limpo. Rode com `--cache false`, ou fora.

## Skills do repositório

Em `.claude/skills/`. O Claude Code as descobre sozinho, e cada uma traz a
própria descrição; este índice existe para humanos e para outros agentes, na
ordem do ciclo.

- `revisar-pr` — conduz um PR do começo ao fim. **Comece por ela**; aponta para as demais.
- `merge-downstream` — traz a `main` para dentro de um ramo de issue.
- `dependencias` — declarar gem no `Gemfile` e conduzir atualização.
- `ciclo-de-revisao` — conduz mudança difícil por rodadas de implementação e revisão independente contra um contrato escrito, com teto de rodadas.
- `provar-candidato` — dá veredito a suspeita de defeito: confirmado, refutado ou plausível.
- `safe-refactor` — mede a mudança pela suíte local, antes e depois.
- `teste-de-mutacao` — mede com o mutant se os specs percebem mudança de comportamento, nos métodos de um ramo ou numa campanha sobre uma área.
- `suite-mariadb` — roda a suíte contra MariaDB em vez do SQLite.
- `homologacao` — compara o SAPOS antes e depois em homologação.
- `release` — integra a issue pronta na `main` e a fecha; quando o mantenedor decide, homologa a `main` e lança a versão (tag, label, release publicada).

### Skill e `AGENTS.md` são procedimento, não diário de bordo

Ao anotar aprendizado numa skill, o teste é: **uma rodada futura faria algo
diferente por causa desta linha?** Passa o mecanismo e a consequência ("a rota X
responde 500 no papel Aluno, ignore"; "`--flatten` é obrigatório, senão a bbox vem
vazia"). Não passa *quando* foi medido, em que versão, qual issue descobriu, nem
que o problema já foi corrigido — isso o `git log` já guarda, e na skill só
cresce. No `AGENTS.md`, o teste é se a frase continua verdadeira quando o
trabalho atual terminar: "estes 4 specs falham hoje em MariaDB" não passa.

Esse contexto tem para onde ir: **comentário na issue**. Medida de antes e
depois, versão em que o defeito aparecia, caminho que a rodada usou para
reproduzir, armadilha que custou tempo — tudo isso é útil, e ali fica junto do
trabalho que o originou, ao alcance de quem for reabrir o assunto.

Duas consequências práticas:

- **Não empilhe rodadas.** Anotação nova sobre o mesmo assunto **substitui** a
  antiga; não vira parágrafo "já corrigido, não procure mais". Lista de ruído
  conhecido é revisada na rodada em que se usa, e entrada que sumiu sai no mesmo
  commit.
- **Exemplo com número de versão apodrece.** Já aconteceu: as restrições citadas
  aqui como reais divergiram do `Gemfile` e passaram a enganar quem lia. Prefira
  a forma genérica; quando o concreto for necessário, cite o arquivo em vez de
  copiar o valor.

Script reusável é conteúdo legítimo de skill, e mora **na pasta da skill** — nunca
referenciado por caminho de uma captura datada, que é descartável.

## Atualização de dependências

Uma gem por passo, alvo no patch mais atual da mesma série; **nunca subir major
ou minor da gem do passo de carona** — isso é decisão separada. A transitiva
que a versão nova exige sobe junto e é relatada; arrastada a major, desfaz o
passo. A exceção é a campanha: no patch tudo anda em lote; do minor em diante a
cauda (transitivas, ferramentas de desenvolvimento e teste) anda em lote por
nível, com `--strict` como teto rígido e bissecção se ficar vermelho, enquanto
o núcleo continua uma gem por passo. Major é sempre um passo à parte. **Piso
de segurança (`>=`) não se declara no `Gemfile`:** ele envelhece calado quando sai a correção seguinte. Quem
garante que o lock não carrega CVE conhecida é o `bundle-audit`, que o CI roda
contra a base de advisories do dia. O resto — conferência do `Gemfile.lock`,
`--strict`, a campanha — está na skill `dependencias`.

## Pontos cegos da suíte

A suíte roda em SQLite; produção é MariaDB com collation `utf8mb4_unicode_ci`
(case-insensitive **e** accent-insensitive) e `STRICT_TRANS_TABLES`. Isso muda
unicidade, ordenação e `LIKE` — num sistema em português, com acento em toda
parte, a diferença é real. Código que os testes nunca executam:

- `Query.run_read_only_query` (`app/models/query.rb`) ramifica por adaptador; o
  bloco `Mysql2` abre um cliente próprio e usa a configuração
  `<env>_read_only`. Protegido por specs com stub em `spec/models/query_spec.rb`.
- `db/seeds/02.reports_notifications.rb` tem um bloco atrás de `unless is_sqlite`
  que só carrega em MySQL.
- **A suíte não carrega os seeds, e é lá que o SQL das consultas executa.**
  `Query#ensure_valid_params` é um `validate` que **roda a consulta**, então o
  `save!` do seed submete cada SQL ao banco. Migration que renomeia ou derruba
  coluna quebra ali — e em nenhum outro ponto da suíte, que nunca semeia. Daí o
  `rake seeds:check` (banco descartável, ~7 s) e o job `seed` do CI, que o roda
  em MariaDB; rode-o localmente ao mexer em esquema. O job é separado de
  propósito: semear o banco do job `test` o contaminaria.
- **O que o `seeds:check` alcança é só a consulta versionada.** Cada instalação
  tem consultas próprias, criadas pela tela, que o repositório não conhece e que
  são a maioria. Para essas existe o `rake queries:check`, que executa as
  consultas **gravadas naquele banco** e lista as que não casam mais com o
  esquema. Rode-o nas instalações reais antes e depois de migration que mexa em
  coluna: consulta quebrada só se manifesta quando alguém abre o relatório ou a
  notificação dispara, o que pode levar meses.
- **Consulta ou template do seed que muda por causa de uma mudança de código ou
  de dado sai na issue dessa mudança**, não em issue à parte. A cópia gravada em
  cada instalação não muda com o seed: ela se acerta depois do deploy, e para
  isso as notas de atualização da versão listam, pelo nome, as consultas e os
  templates alterados.
- **Validação guardada por `current_user` quase não roda.** O `current_user`
  visível nos modelos vem do active_scaffold e é preenchido **por requisição**;
  fora de uma, ele é nil. `User#roles_valid?` abre com
  `return if current_user.blank?`, então na suíte a linha do `return` executa
  centenas de vezes e o corpo só nos specs de requisição que gravam usuário
  pela tela (`spec/requests/users_role_escalation_spec.rb` percorre os ramos
  de escalação de papel). Spec de modelo não alcança nenhum deles.

A consequência sai do teste e alcança o reparo de dado: **a mesma alteração feita
pela tela e por script produz estados diferentes.** Desmarcar o último papel de um
usuário pela tela cai no corpo do `roles_valid?`, que repõe o papel Desconhecido;
o mesmo `update` por console ou rake deixa o usuário sem papel nenhum e com
`actual_role` nulo. Para consertar dado que a aplicação sabe consertar, prefira a
tela, ou replique o caminho dela por inteiro.

Ao mexer nesses pontos, valide em homologação — verde local não basta.

## Migrations

**Migration nova não usa model da aplicação.** Ela roda com o código do
checkout em que a atualização acontece, não com o da época em que foi escrita:
o model que ela citar pode ter perdido a coluna, ganhado validação ou callback,
ou depender de tabela que uma migration posterior da mesma versão ainda vai
criar.

- O dado de que a mudança de estrutura depende (mover de coluna, normalizar
  valor, preparar para restrição) vai na migration em SQL, que tem de valer em
  SQLite e em MariaDB.
- Quando o Ruby ajudar, a classe é declarada na própria migration, herda direto
  de `ActiveRecord::Base` e só aponta a tabela, como em
  `db/migrate/20261025120000_change_affiliation_dates_to_date.rb`.
- O que a migration grava não passa por validação, callback nem PaperTrail. O
  que precisa de regra do model não é assunto de migration: roda depois de
  todas elas, como tarefa de dados.

Dezenas de migrations antigas usam model; não as tome por modelo.

## Monkey-patches

`config/initializers/` mistura configuração comum com correções que dependem de
interno de gem. Estas são as que dependem — primeiros suspeitos num upgrade, e
cada uma explica o porquê no próprio cabeçalho:

- Rails e active_scaffold: `fix_url_for.rb`,
  `active_scaffold_disable_null_comparators.rb`,
  `fix_session_store_dirty_tracking.rb` (`prepend` no `find_session` privado do
  `ActiveRecordStore`), `active_scaffold_date_picker_raw_value.rb` (`prepend`
  em `ActiveScaffold::AttributeParams`, porque o bridge `date_picker` só
  define o método que ele sobrescreve depois dos initializers) e o
  `LogTruncater` escondido dentro de `filter_parameter_logging.rb`, que chama
  o `sql` original por `super_method`.
- active_scaffold, entrada que a gem aceita da URL sem conferir:
  `active_scaffold_embedded_conditions.rb` (`prepend` em
  `ActiveScaffold::Finder`; só o marcador de pendência vale em
  `embedded[conditions]`), `active_scaffold_embedded_constraints.rb`
  (`prepend` em `ActiveScaffold::Constraints`; nada de `embedded[constraints]`
  vale, nem no filtro da lista nem no setter do registro novo — o SAPOS não
  embute lista com `constraints:`, e quem passar a embutir precisa mexer
  aqui), `active_scaffold_date_trend_unit.rb` (`prepend` em
  `Finder::ClassMethods#datetime_from_to` — não em `condition_for_datetime`, que
  o bridge `date_picker` apelida e cujo apelido perderia o `super`) e
  `active_scaffold_return_to.rb` (`prepend` em `Helpers::ControllerHelpers`;
  `return_to` só interno). Os quatro entram por `prepend` no módulo porque a
  chamada `active_scaffold` inclui o módulo em cada controller, na frente de um
  método do `ApplicationController`.
  `spec/requests/scaffold_embedded_constraints_spec.rb` percorre os scaffolds.
  O método redefinido mantém a visibilidade da gem: público, ele vira ação em
  todo controller que inclui o módulo, e o
  `spec/config/initializer_action_methods_spec.rb` acusa.
- active_scaffold, envoltório da resposta: `active_scaffold_adapter.rb`
  (`prepend` em `ActiveScaffold::ActionController`, no `process_action`). O
  link que abre dentro da lista ou em janela pede em `adapter` o envoltório da
  resposta. O SAPOS aceita dois, os que o JavaScript da gem manda
  (`_list_inline_adapter` e `_popup_adapter`); fora deles a resposta sai sem
  envoltório, como a do pedido comum. O módulo da gem
  entra em `ActionController::Base` por `prepend`, num `on_load` que roda
  depois do nosso; por isso o `prepend` é nele, e não na Base. Ao atualizar a
  gem, confira se o JavaScript segue mandando só esses dois nomes e se é ainda
  o `render` desse módulo que os lê. `spec/requests/scaffold_adapter_spec.rb`
  percorre as listas.
- active_scaffold, id de campo de formulário: `active_scaffold_input_id.rb`
  (`prepend` em `Helpers::FormColumnHelpers#active_scaffold_input_options`).
  O id que a gem gera passa pelo `clean_id` dela: só letra, dígito, `-` e
  `_`. O id que a view passa em `options` fica como veio.
  `spec/requests/scaffold_input_id_from_url_spec.rb` cobra isso.
- active_scaffold, filtro da lista vindo da URL:
  `active_scaffold_list_url_columns.rb` (`prepend` em
  `ActiveScaffold::Actions::Core#conditions_from_params`). A gem filtra a
  lista por qualquer parâmetro da URL com nome de coluna do banco do modelo —
  igualdade, faixa e diferença —, e o filtro vale também para o PDF e o lote
  montados sobre a lista; aqui só filtra, por igualdade, a coluna que o
  controller declara em `active_scaffold_list_url_columns`. Tela que abre a
  lista de outro scaffold com coluna na URL precisa da coluna declarada lá.
  `spec/requests/scaffold_list_url_filter_spec.rb` percorre as listas.
- active_scaffold, agrupamento da lista vindo da URL:
  `active_scaffold_grouped_search.rb` (`prepend` em
  `ActiveScaffold::Actions::FieldSearch::InstanceMethods#grouped_search?`). A
  gem agrupa a lista pelo que a URL nomeia em `search[active_scaffold_group]`
  — qualquer coluna do modelo, que a lista agrupada imprime — e guarda a busca
  na sessão, onde o nome que não é coluna derruba a lista a cada visita; aqui
  só agrupa pelo que o scaffold oferece em `field_search.group_options`, e o
  SAPOS não oferece nenhum. `spec/requests/scaffold_list_url_filter_spec.rb`
  cobra isso.
- active_scaffold, escopo de lista aninhada vindo da URL:
  `active_scaffold_nested_scope.rb` (`prepend` na classe singleton de
  `ActiveScaffold::DataStructures::NestedInfo`, em `get`, por onde passam a
  lista e o formulário). A gem aceita como escopo da lista aninhada
  (`named_scope`) qualquer nome que venha na URL; aqui só vale o que o scaffold
  do pai declara com `config.nested.add_scoped_link`, e o resto é ignorado: a
  lista abre sem aninhar. O SAPOS não declara nenhum e aninha só por associação
  (`association`), que segue pela gem. Assume que `get` devolve nil para o
  pedido que não é aninhado. `spec/requests/scaffold_nested_scope_spec.rb`
  percorre os scaffolds e as listas aninhadas que as telas oferecem.
- active_scaffold, linha de subformulário pedida pelo id:
  `active_scaffold_subform_associated_record.rb` (`prepend` em
  `ActiveScaffold::Actions::Subform`, nos protegidos `find_associated_record`
  e `do_edit_associated`). A gem devolve como linha de formulário o registro
  associado que a URL pede (`associated_id`), buscado pelo id cru; aqui ele
  sai do `accessible_by` de leitura. A aba da linha nova (`tabbed_by`), que a
  gem resolve pela classe e pelo nome vindos da URL, é ignorada: o SAPOS não
  tem subformulário em abas. `spec/requests/edit_associated_scope_spec.rb`
  percorre os scaffolds por perfil.
- active_scaffold, "Adicionar Existente" do subformulário:
  `active_scaffold_add_existing.rb` (`prepend` em
  `Helpers::FormColumnHelpers#column_show_add_existing`). A gem oferece no
  rodapé a linha que está com a chave do pai nula; aqui só o `belongs_to`
  oferece existente, para trocar o registro escolhido, e a linha que guarda a
  chave do pai (`has_many`, `has_one`) só entra como nova. Por isso o
  `create_associated_record_form` do JavaScript da gem nunca recebe linha
  existente de coleção, o único caminho em que ele chama o `.size()` que o
  jQuery 3 tirou: quem voltar a oferecê-la repõe o método. Ao atualizar a
  gem, confira se é ainda esse helper que decide a oferta no rodapé e procure
  `.size()` nos assets dela: chamada nova fora desse caminho pede o método de
  volta. `spec/requests/subform_add_existing_spec.rb` percorre os scaffolds.
- active_scaffold, campo de subformulário que se atualiza (`update_columns`):
  `active_scaffold_render_field_scope.rb` (`prepend` em
  `ActiveScaffold::Actions::Core#find_from_scope`, que o substitui sem
  `super`: ao atualizar a gem, compare os dois). O POST `render_field` diz em
  `scope` onde a linha está no formulário pai
  (`[scholarship_durations][12]`); aqui cada parte é associação da classe do
  registro, o registro com id é um que o Ability deixa ler (conferido no banco,
  não na cópia em memória que a gem faz da linha enviada), e o do fim é do
  modelo do scaffold que responde. O `scope` fora do formato devolve nil, como
  a gem para a parte que não existe, e o campo sai de um registro novo: não
  vira recusa porque o formulário de aluno e matrícula da candidatura manda um
  `scope` fora do formato (`_enrollment`) e depende disso.
  O pedido que não aponta para campo nenhum do formulário volta sem campo, a
  resposta da gem à coluna que ela não conhece, em vez de exceção (`prepend`
  em `render_field_for_update_columns` e em `updated_record_with_form`, com
  `super`). Ao atualizar a gem, confira se ela ainda procura no segundo a
  linha enviada e se ainda só lê o formulário (`record`) do pai que o usuário
  pode criar: é o que deixa o da candidatura responder sem ele.
  `spec/requests/scaffold_render_field_scope_spec.rb` percorre os scaffolds e
  os campos que as telas atualizam.
- active_scaffold, edição em linha: `active_scaffold_inplace_edit.rb`
  (`prepend` em `ActiveScaffold::Actions::Update#update_column` e em
  `ActiveScaffold::Actions::Core#render_field_for_inplace_editing`). A gem
  lê e grava pela edição em linha qualquer coluna do scaffold, antes do que o
  formulário da tela confere; aqui as duas rotas só valem para a coluna com
  `inplace_edit` ligado, e o SAPOS não liga nenhuma.
  `spec/requests/scaffold_inline_edit_spec.rb` cobra isso.
- active_scaffold, envio sem os campos do formulário:
  `active_scaffold_record_param.rb` (`prepend` em
  `ActiveScaffold::Actions::Update`, em `update` e `update_save`, e em
  `ActiveScaffold::Actions::Create`, em `create` e `do_create`). A gem lê
  `params[:record]` sem conferir se veio; aqui o envio sem o conjunto, ou com
  texto ou lista no lugar dele, responde 400 sem gravar e deixa um aviso no
  log, sem os parâmetros. A resposta sai do controller porque a exceção que
  escapa vira e-mail de erro, mesmo a que o Rails responde com 400. A
  conferência vem depois da autorização, para que quem não pode alterar o
  registro receba a recusa, e não o 400. Controller que trata a falta por conta
  própria põe um conjunto vazio no lugar antes do `super`, como o `do_update`
  da candidatura. Ao atualizar a gem, confira se a edição ainda grava pelo
  `update_save` (`attributes`, `no_record_param_update`) e a criação pelo `do_create`
  (`options[:attributes]`), e se só `update` e `create` os chamam.
  `spec/requests/scaffold_record_param_spec.rb` percorre os scaffolds e os
  formulários que as telas oferecem.
- recordselect, entrada que a gem aceita da URL sem conferir:
  `record_select_url_conditions.rb` (`prepend` em `RecordSelect::Conditions`).
  A gem filtra o seletor por qualquer parâmetro da URL com nome de coluna do
  modelo, e coluna de texto entra por `LIKE` com o padrão da URL; aqui só
  filtra a coluna que o controller do seletor declara em
  `record_select_url_columns`. Formulário que abre um seletor com
  `options[:params]` precisa da coluna declarada lá.
  `spec/requests/record_select_url_params_spec.rb` percorre os seletores.
- active_scaffold, resposta que a gem oferece sem a tela pedir:
  `active_scaffold_response_formats.rb` (`prepend` em
  `ActiveScaffold::Actions::Core#default_formats`). O scaffold só responde em
  HTML e JS; a gem oferece também JSON e XML em toda ação, com a coluna crua e
  o registro associado inteiro, por fora dos helpers de coluna e do que a tela
  esconde por papel. `spec/requests/scaffold_response_formats_spec.rb` percorre
  os scaffolds e acusa o formato que voltar a responder.
- carrierwave-activerecord (o fork), as duas saem com ele:
  `carrierwave_activerecord_no_overwrite.rb` (`prepend` na classe singleton
  de `CarrierWave::Storage::ActiveRecord::File`, em `create!`): a linha de
  `carrier_wave_files` já guardada não é regravada por envio novo com o
  mesmo identificador. `carrierwave_activerecord_safe_delete.rb` (`prepend`
  em `File`, `delete_all` na singleton, `delete` e `destroy!` na classe;
  `before_destroy` no `ActiveRecordFile`): a linha não se apaga pela
  aplicação, nem a que ficou sem dono; o CarrierWave apagava o arquivo dos
  outros donos ao excluir um dono ou desfazer uma gravação. O reaproveitamento
  não escreve na linha compartilhada: trava ou data renovada ali derruba, em
  MariaDB, gravações simultâneas.
- Devise e Warden, registro da tentativa de acesso: `auth_attempt_log.rb`
  (`Warden::Manager.before_failure`, mais um `before_action` nos controllers de
  senha, confirmação e desbloqueio). Reconhece o POST do `sessions#create` por
  `opts[:scope] == :user` e `env["devise.allow_params_authentication"]`: nem o
  `opts[:recall]` (o hook de ativação do Devise lança um hash sem `recall` na
  conta não confirmada com a senha certa) nem o caminho (varia com query
  string, formato e subcaminho) servem. Assume que todo `throw :warden` passa
  pelo `call_failure_app`, que roda o `before_failure` uma vez com o env da
  requisição; que o `Devise::SessionsController` grava a chave só no `create`,
  num `prepend_before_action` anterior a qualquer chamada ao Warden, e que a
  estratégia de senha a lê para aceitar a credencial do formulário; que os
  lançadores levam `scope`; que o `http_authenticatable` está desligado; que
  há um escopo só; e que o `Users::SessionsController` não redefine o `create`
  nem pula esse `before_action`. Nos três formulários repete a busca do Devise
  (`find_or_initialize_with_errors` e, na confirmação com `reconfirmable`,
  `find_by_unconfirmed_email_with_errors`). No login chama a
  `User.find_for_database_authentication` do SAPOS, sem o filtro do Devise.
  `spec/requests/users/auth_attempt_log_spec.rb` percorre as formas do
  endereço, os estados da conta e os três formulários.
- devise_invitable, mensagem do login: `User#unauthenticated_message`
  sobrescreve o do módulo, que devolve `:invited` para convite pendente e
  diria que a conta existe; aqui o `:invited` vira `:invalid` e o resto
  segue com o `super`. Quem atualizar o devise_invitable confere se o login
  continua sem distinguir convite pendente: o exemplo "convidada, convite não
  aceito" de `spec/requests/users/login_lockout_spec.rb` falha com a mensagem
  comum para qualquer senha, o de conta não confirmada ainda recebe a própria
  mensagem (vem do `inactive_message`, pelo hook de ativação, não deste
  método), e `spec/models/user_unauthenticated_message_spec.rb` confere que
  só o `:invited` é trocado. A neutralidade da conta bloqueada vem do
  `Lockable#unauthenticated_message`, que lê o `Devise.paranoid`.
- Warden, POST de login recusado por token CSRF:
  `ApplicationController#notify_invalid_token` lê o usuário da sessão por
  `warden.user(scope: :user, run_callbacks: false)`. O `current_user` do
  Devise é `warden.authenticate`, que roda a estratégia de senha com os
  parâmetros do POST recusado (a chave `devise.allow_params_authentication` já
  foi gravada antes da conferência do token), e o login recusado não pode
  testar a credencial. Quem mexer nesse caminho ou atualizar o Warden
  confere `spec/requests/users/login_csrf_spec.rb`.
- Devise, cookie de "lembrar de mim" de conta bloqueada:
  `devise_rememberable_locked_message.rb` (`prepend` em
  `Devise::Strategies::Rememberable`, no `validate` privado herdado de
  `Authenticatable`). Com `Devise.paranoid` o `Lockable` devolve sempre a
  mensagem de credencial inválida; aqui, fora do POST de login (a mesma chave
  `devise.allow_params_authentication`), o cookie de conta bloqueada diz
  "Sua conta está bloqueada.". Quem atualizar o Devise confere o caso 2,
  linha 15, de `spec/requests/users/login_lockout_spec.rb`.
- CarrierWave, linha de campo de texto que recebe arquivo:
  `Admissions::FilledFormField#changed_for_autosave?` (redefinido sobre o do
  Rails) só consulta `file_cache` com `remove_file?` ligado, porque
  `file_cache` põe o arquivo guardado na memória (uma busca em
  `carrier_wave_files`) e, sem `remove_file`, o arquivo novo já altera a
  coluna, o que o `super` vê. Quem atualizar o CarrierWave confere os dois
  fatos em `spec/models/admissions/filled_form_field_file_outside_spec.rb`
  (as buscas contadas e o autosave com `remove_file`).
- active_scaffold, campo de arquivo que volta marcado para remoção:
  `ApplicationHelper#carrierwave_marked_for_removal` copia a marcação do
  campo que o bridge `carrierwave` da gem desenha (`bridges/carrierwave/form_ui.rb`)
  no estado em que o `active_scaffold.js` o deixa depois do clique em
  "Remover arquivo": arquivo escondido, `remove_<coluna>` marcado, escolha de
  outro à vista. A gem só desenha o campo sem a marca. Quem atualizar o
  active_scaffold compara os dois e roda
  `spec/features/admission_refused_submission_spec.rb`.
- cocoon, linha removida que volta do servidor, em JavaScript:
  `app/assets/javascripts/form_widgets/cocoon_removed_rows.js`. O `cocoon.js`
  esconde a linha que volta marcada para remoção
  (`.remove_fields.existing.destroyed`) em `$(document).on("ready ...")`,
  evento que o jQuery 3 não dispara; aqui ela é escondida em `$(function)`.
  Sem isso, a formação ou o pedido de carta que o candidato removeu reaparece
  quando o servidor recusa o envio. Quem atualizar o cocoon confere se ele
  ainda marca a linha com essas classes e com `data-wrapper-class`; o arquivo
  sai quando o cocoon a esconder em `$(document).ready` ou deixar de ser
  usado. Os exemplos de recusa de
  `spec/features/admission_apply_removed_row_spec.rb` cobram isso.
- Prawn: `prawn-grouping.rb`, cópia de patch de terceiro que usa `state.page` e
  `@bounding_box`. Suspeito num upgrade do Prawn, não do Rails.
- prawn-table: `prawn_actual_text.rb` (`prepend` no `draw_content` privado de
  `Prawn::Table::Cell::Text`, mais o `@pdf` da célula e o `renderer` do Prawn),
  que faz o quadro de horários falar ao leitor de tela.
- Capybara, fora dos initializers, só nos testes (o `spec/README.md`, §4,
  lista os mesmos):
  `spec/support/capybara_chrome_reset.rb` (`prepend` no `execute_cdp` privado
  de `Capybara::Selenium::Driver::ChromeDriver`). O `reset!` entre exemplos
  limpa o Chrome com a origem `*`, que o Chrome passou a recusar, e todo
  feature spec quebrava nele; sai quando o Capybara corrigir (a issue está
  no cabeçalho do arquivo). E `spec/support/wait_for_ajax_helpers.rb`
  (`prepend` em `Capybara::Node::Base#synchronize`), que repete a espera
  quando o Chrome acusa nó obsoleto do CDP depois de navegar.
- Ruby, só nos testes: `spec/support/no_network.rb` (`prepend` em `TCPSocket`,
  `Socket` e no `Socket.tcp`). Conexão TCP para fora da máquina falha na hora
  com `Errno::ENETUNREACH`. Quem atualizar o Ruby confere
  `spec/config/suite_no_network_spec.rb`: ele percorre as formas de abrir
  conexão, inclusive a do `Net::HTTP`.
- simplecov, só ao gravar o mapa do mutant: `spec/support/coverage_map_pause.rb`
  (`include` em `SimpleCov::TestTracker`; usa o `@segment` e o `close_segment`
  privados). Tira do mapa a montagem do conjunto de dados das matrizes. Quem
  atualizar o simplecov confere `spec/config/suite_coverage_map_spec.rb`.

`schema_plus_alternative.rb` é o que olhar primeiro: reabre
`ActiveRecord::Migration` e transforma `add_foreign_key` e `remove_foreign_key`
em no-op, para que a migration de 2013 do schema_plus — assinatura multi-coluna,
incompatível com a do Rails — ainda replique. O silêncio não distingue quem
chama: o `db/schema.rb` declara 17 chaves estrangeiras e o `db/test.sqlite3`
carregado a partir dele não tem nenhuma. O no-op está na `Migration`, não no
adaptador: `db:schema:load` produz zero chaves também em MariaDB, e `db:migrate`
num banco vazio não é rota alternativa — ele carrega o `schema.rb` e marca as
versões em vez de executar as migrations. Quem for **regenerar o `db/schema.rb`**
sente isso: o dump de qualquer banco montado localmente sai sem o bloco de
`add_foreign_key`, que tem de ser reposto à mão. E o dump tem de sair de SQLite:
o de MariaDB acrescenta `charset:` e `collation:` em cada tabela, e o arquivo
versionado é neutro de adaptador.

`can_destroy.rb`, `i18n_model.rb` e `types.rb` também abrem classe do Rails, mas
só acrescentam método — o risco ali é colisão de nome, não mudança de
comportamento.

## Dados sensíveis

Dado de pessoa real — nome, e-mail, CPF, matrícula, nota — não vai para o que
se publica: commit, documentação, wiki, release, issue, PR e seus comentários.
Nem para arquivo dentro do checkout, mesmo ignorado: está a um `git add` de ser
publicado. Descreva achados genericamente: "aluno com nome acentuado",
"registro id NNNN".

**O que cada instalação criou pela tela também não vai para issue nem PR.**
Consulta, notificação, template e variável são da instalação, e o repositório não
os conhece; o mesmo vale para contagem medida numa instalação. Na issue,
descreva a classe do problema ("consultas criadas pela tela que citam coluna
renomeada") e o conserto genérico, sem nome, SQL, instância nem número. O que
vem do seed ou de migration está no repositório e pode ser citado.
**Editar não apaga:** o GitHub guarda o histórico
de edição, e a troca de título fica na linha do tempo. O que escapou só sai
apagando o comentário ou a issue.
