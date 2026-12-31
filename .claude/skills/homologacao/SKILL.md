---
name: homologacao
description: Compara o SAPOS antes e depois de uma mudança em homologação, capturando telas, PDFs e planilhas nas duas versões e apontando o que divergiu. Use ao validar upgrade de dependência, atualização de framework ou refatoração ampla, quando a suíte verde não é evidência suficiente. Exige uma instância de homologação separada da de produção; executada pelo mantenedor ou por quem ele designar.
---

# Homologação comparativa (safe refactor)

**Pré-condições.** Executada pelo mantenedor ou por quem ele designar. Existe
uma instância de homologação separada da de produção, cujo banco é cópia do de
produção, com conta administrativa na aplicação, shell no servidor e o arquivo
de credenciais descrito em "Pré-requisitos". O banco traz dado real: valem a
seção "Dados sensíveis" do `AGENTS.md` e a trava de e-mail descrita em "Regras
de segurança".

Se a instalação mantém parâmetros locais para esta skill (o contexto da sessão
aponta onde), leia-os antes de começar.

Valida uma mudança rodando a aplicação **duas vezes contra o mesmo banco** — antes
e depois — e comparando o resultado. Serve para o que a suíte não cobre: MariaDB
real, dado real, Apache+Passenger, assets compilados, geração de PDF e planilha.

O valor está no controle: mesmo host, mesmos dados, só o código muda. Sem isso,
não há como separar diferença de código de diferença de ambiente.

## Pré-requisitos

- ImageMagick (`magick`) e `unzip`. O `compare_binary.rb` mede pelo composite do
  `magick`, não pelo binário `compare` — ver "Diferença esperada em PDF".
- `chromedriver` compatível com o Chrome instalado. Se os feature specs
  começarem a falhar no baseline, provavelmente o Chrome se atualizou e o
  chromedriver ficou para trás. Não adivinhe pela pasta do cache — pergunte ao
  Selenium Manager qual driver ele vai usar de verdade, que é quem decide:

  ```bash
  $(gem contents selenium-webdriver | grep 'bin/macos/selenium-manager') \
    --browser chrome --output json
  ```

  Ele usa o driver do `PATH` quando o major casa com o do Chrome, e só então
  recorre ao `~/.cache/selenium` (ou a um download). Um cache desatualizado não é,
  por si, problema.
- Firefox instalado, se a rodada for capturar também nele (ver "Capturando por
  navegador"). O geckodriver o Selenium Manager resolve sozinho:
  `... selenium-manager --browser firefox --output json`.
- Um arquivo de credenciais **fora do repositório**, com `chmod 600`, contendo as
  variáveis abaixo. Elas ficam juntas de propósito: amarrar a URL às credenciais
  evita apontar uma senha de homologação para outro ambiente.

```bash
# ~/.sapos_staging_env

# Login na tela do SAPOS: scripts de captura e sondas
export SAPOS_STAGING_URL=https://.../staging
export SAPOS_STAGING_USER=...          # login de administrador na aplicação
export SAPOS_STAGING_PASS='...'        # aspas SIMPLES: protegem espaço, $, ! e crase

# Comando dentro da aplicação, no servidor:
#   ssh $SAPOS_STAGING_SSH "sudo -i -u $SAPOS_STAGING_APP_USER bash -lc 'cd $SAPOS_STAGING_APP_DIR && …'"
export SAPOS_STAGING_SSH=...           # destino do ssh (host ou alias do ~/.ssh/config)
export SAPOS_STAGING_APP_USER=...      # conta do sistema operacional que roda a aplicação
export SAPOS_STAGING_APP_DIR=...       # pasta da aplicação (caminho absoluto)
```

As três últimas servem só ao que roda dentro da aplicação, no servidor: a trava
de e-mail, a limpeza do exercício de e-mail e a do `probe_submissao.rb`. O
`sudo -i` abre a sessão da conta que roda a aplicação — o Ruby, as permissões e
a configuração do banco são dela.

**`SAPOS_STAGING_URL` e `SAPOS_STAGING_APP_USER` têm de conter `staging`.** É
a trava contra apontar para produção: os scripts recusam a URL sem a palavra
(alguns aceitam `--force`; os que carregam o `explore_common.rb` recusam por
ele); o que roda no servidor recusa a conta — as funções `na_instancia` e
`runner` olham a variável, e o `trava_email.rb` e o `limpa_exercicio_email.rb`
olham a conta que de fato os executa. Script novo que roda no servidor confere a conta do mesmo
jeito. A palavra é fixa de propósito — configurável, ela viria do mesmo arquivo que a
URL e erraria junto com ela. Instância de homologação com outro nome precisa
de `staging` na URL e na conta.

Carregue com `set -a; source ~/.sapos_staging_env; set +a` antes de cada script.

## Ordem de execução

A ordem importa: escrita muda o que a captura enxerga, então cada lado escreve
**antes** de ser fotografado, nunca entre as duas fotos.

0. **Levante o roteiro das issues da rodada.** As issues e os PRs que a
   versão nova traz estão nos commits entre as duas versões (`git log
   <antes>..<depois> --format='%h %s%n%b' | grep -oE '#[0-9]+' | sort -u`;
   trabalho de vulnerabilidade não tem número, e o roteiro dele sai do
   diff). Separe as atendidas das só citadas e leia cada atendida inteira,
   corpo e comentários, e o PR dela: quem a fechou costuma deixar ali o
   que a homologação precisa exercitar (papel, tela, dado, pergunta sobre
   o lado antigo). Sem roteiro escrito, ele sai do diff: cada
   comportamento que a mudança acrescenta ou altera e que a suíte não
   alcança é um item. Cada item entra na rodada **nos dois lados**: junto
   da passada de escrita (passos 2 e 6) se escreve e se desfaz, no passo 4
   se não se desfaz.

   **Cada item tem a sua sonda antes do passo 1.** Para cada um, nomeie o
   script que o mede (desta pasta ou da pasta da rodada) e o que ele lê;
   o item sem script ganha sonda agora, sobre o `explore_common.rb`, e ela
   roda uma vez contra a versão no ar antes de começar. O caso que a cópia
   não tem (registro repetido, arquivo grande, estado raro) a sonda monta
   e desfaz no mesmo lado, pela tela quando a tela o permite, pelo
   servidor quando não. Item que nenhuma sonda alcança na staging é
   decisão do mantenedor, levada a ele antes do passo 1. O passo termina
   com o relatório listando cada issue atendida, o roteiro dela e, item a
   item, a sonda que o mede, ou "sem roteiro".
1. **Deploy da versão atual de produção** em homologação.
2. **Passada de escrita no lado "antes"** — ver "Passada de escrita". Ela
   desfaz o que escreve e repõe as travas, então o lado volta ao estado em que
   começou.
3. **Captura "antes"** — os três conjuntos, em diretórios separados. Com
   instrumento novo, duas vezes seguidas: é o controle A/A (ver "Verifique o
   instrumento, não só o sistema").
4. **Ações de escrita adicionais** que a rodada queira exercitar e que **não** se
   limpam (disparo de notificação, por exemplo), e **nova captura** dos conjuntos
   afetados, para que os dois lados reflitam o mesmo estado: a lista inteira, em
   pasta nova, que passa a ser sozinha a do conjunto na comparação.
5. **Deploy da versão nova.**
6. **Passada de escrita no lado "depois"**, idêntica à do passo 2.
7. **Captura "depois"**, idêntica à do passo 3.
8. **Comparação** — as capturas e os JSON das duas passadas de escrita.

Entre 3 e 7 o banco **não pode ser reimportado**. Uma cópia nova traria
edições feitas em produção no meio do caminho, e diferenças de dado apareceriam
como se fossem de código.

Pelo mesmo motivo, as listas de rotas têm de ser as **mesmas** nos dois lados. Se
uma delas mudar no meio do ciclo — rota acrescentada, rota removida —, capture o
"depois" com a lista que produziu o "antes" (`git show <commit>:<arquivo>` para
um caminho fora do repositório) e só então adote a nova. Sem isso a comparação
acusa a rota que você mexeu, misturada com o que ela deveria medir.

**A cópia pode vir sem a tabela `versions`**, se o processo de cópia a omitir.
Mudança que lê o paper_trail — migration que reconstrói histórico a partir das
versões, tela de log — homologada sem ela roda sobre tabela vazia e passa sem
medir nada. Nesse caso, peça ao mantenedor a cópia completa antes do passo 1.

### Onde as capturas ficam

Tudo mora numa pasta de capturas **fora do repositório** (contêm dado real —
ver "Regras de segurança"); onde ela fica é parâmetro local da instalação (ver
"Pré-condições"). Uma pasta por versão capturada, nomeada
`<data>_v<versão>_<rótulo>`, com `html/`, `extra/` e `bin/` dentro:

- `<data>` — dia da captura (`AAAA-MM-DD`), para ordenar cronologicamente.
- `<versão>` — a do cabeçalho, no alto à direita (`Versão 7.15.21-27-gc0e804a2`).
  Ela aparece **antes da autenticação**, então um `curl -sL "$SAPOS_STAGING_URL/users/sign_in"`
  já a devolve; não é preciso subir navegador só para conferir qual build está
  no ar. Ela identifica o
  código exato.
- `<rótulo>` — o que aquela versão é (`producao`, `rails72`, `security_updates`).

As pastas antigas ficam ali como arquivo das rodadas anteriores; não as apague ao
começar uma nova. Cada rodada compara duas dessas pastas — a "antes" e a "depois".

```bash
setopt interactive_comments
# sem ela, num zsh interativo, o "#" dos exemplos vira argumento
set -a; source ~/.sapos_staging_env; set +a
S=.claude/skills/homologacao
CAP=<pasta de capturas>          # fora do repositório

# Ajuste as duas versões à rodada. Nomeie pela versão do cabeçalho de cada deploy.
ANTES=$CAP/<data>_v<versão>_<rótulo>
DEPOIS=$CAP/<data>_v<versão>_<rótulo>

bundle exec ruby $S/capture_html.rb   $ANTES/html   $S/routes_html.txt
bundle exec ruby $S/capture_html.rb   $ANTES/extra  $S/routes_extra.txt
bundle exec ruby $S/capture_binary.rb $ANTES/bin    $S/routes_binary.txt

# ... deploy da versão nova, e o mesmo com $DEPOIS/{html,extra,bin}

ruby $S/compare_html.rb   $ANTES/html  $DEPOIS/html
ruby $S/compare_html.rb   $ANTES/extra $DEPOIS/extra
ruby $S/compare_binary.rb $ANTES/bin   $DEPOIS/bin
```

## O que cada lista cobre

- `routes_html.txt` — índices do active_scaffold, relatórios e telas de apoio.
  Rotas GET sem parâmetro, geradas de `rails routes`.
- `routes_extra.txt` — telas de registro individual e as de **simulação**, que
  são o único ponto da varredura que executa `Query.run_read_only_query` pelo
  ramo `Mysql2`. Rodam com `skip_update: true`: não escrevem nem enviam e-mail.
- `routes_binary.txt` — PDFs e planilhas, que exercitam `prawn` e `caxlsx`.

Os ids são de registros existentes em homologação. Se o banco for reimportado,
confira-os antes de rodar.

### Capturando por papel

O `ability.rb` decide pelo papel **ativo** (`actual_role`), não pelo conjunto de
papéis da conta: ter `ROLE_ALUNO` não basta para abrir `/enrollment/:id`. O
`capture_html.rb` aceita `--role=<nome do combo>` e troca o papel pelo próprio
seletor do cabeçalho antes de capturar, conferindo depois que ele pegou.

```bash
bundle exec ruby $S/capture_html.rb $ANTES/aluno $S/routes_aluno.txt --role=Aluno
```

Cada papel vai para um diretório próprio, e a comparação é sempre papel contra o
mesmo papel. O combo só é renderizado para contas com **dois ou mais** papéis —
com um só, o script aborta dizendo isso, em vez de capturar as telas do papel
errado.

**Passe `--role` sempre, inclusive para o administrador.** O papel ativo é
gravado no usuário (`actual_role`) e **atravessa execuções**: uma captura sem
`--role` herda o que a anterior deixou e capturaria as telas administrativas como
aluno, sem erro nenhum. O script grava o papel usado em `papel.txt` dentro do
diretório de saída e avisa quando herdou — confira esse arquivo antes de comparar.

### Recapturando uma rota

A captura nunca escreve por cima: com qualquer conteúdo na pasta de saída, os dois
scripts abortam antes de abrir o navegador. Rota que saiu com `ERRO`, `HTTP 0`,
`LOGIN` ou `IMAGEM PENDENTE` se captura de novo, com uma lista só dela, numa pasta
nova ao lado: `html_r1`, a seguinte em `html_r2`.

```bash
echo /rota_da_tela > $LADO/telas_r1.txt       # uma rota por linha
bundle exec ruby $S/capture_html.rb $LADO/html_r1 $LADO/telas_r1.txt --role=<papel da captura>

echo /rota_do_pdf > $LADO/binarios_r1.txt
bundle exec ruby $S/capture_binary.rb $LADO/bin_r1 $LADO/binarios_r1.txt
```

O comparador recebe as pastas de cada lado em ordem, separadas por vírgula, sem
espaço. Para cada rota vale a última pasta que a tem:

```bash
ruby $S/compare_html.rb   $ANTES/html,$ANTES/html_r1 $DEPOIS/html,$DEPOIS/html_r1
ruby $S/compare_binary.rb $ANTES/bin,$ANTES/bin_r1   $DEPOIS/bin
```

A saída abre com o que veio de recaptura:

- `RECAPTURADAS no antes` (ou `no depois`): cada rota das pastas seguintes, como ela
  saiu em cada pasta e qual vale. `(vale, com problema)` é a que vale e saiu com
  erro, status diferente de 200, tela de login, imagem pendente ou 0 artefatos.
  `completada` é a rota que a base não tinha: captura comum, comparada mesmo com erro.
- `NAO COMPARADAS`: a rota refeita que continua com problema, e a que uma pasta
  seguinte pediu ou trouxe e falta num dos lados. Com uma pasta por lado esta seção
  não sai, e a rota que falta se procura à mão (ver "Verifique o instrumento, não só
  o sistema").

Rota que vale com problema, refeita ou completada:

- Problema da captura (conexão que caiu, login, imagem pendente): recapture na pasta
  seguinte.
- **Erro do servidor que se repete no "depois" e não está no "antes" é achado da
  versão nova**, não captura ruim: relate-o. Para o comparador acusar a mudança de
  status, tire da linha de comando a pasta que repetiu o erro, e a captura anterior
  volta a valer.

As condições são as da base: mesmo papel, mesmo navegador, mesma versão no ar.
**Recapture o "antes" antes do deploy.** O comparador aborta quando papel, navegador
ou versão diferem entre as pastas de um lado, e avisa quando o tempo limite difere
entre os lados. Duas condições só você confere:

- o `capture_binary.rb` não tem `--role` nem registra o papel: usa o que a última
  captura ou sonda deixou ativo na conta. Rode-o logo depois de um
  `capture_html.rb` com o `--role` da base;
- as listas do active_scaffold guardam busca e ordenação na sessão: recapture a rota
  de lista junto com as da mesma tela que vêm antes dela no arquivo de rotas.

Captura interrompida se completa do mesmo jeito: as rotas que faltam, numa `_r1`. Até
lá o comparador aborta e diz quais são.

### Rota que estoura o tempo limite

A rota sai com `ERRO` e `Net::ReadTimeout` (binário) ou `TimeoutError` (tela)
quando passa do limite por rota: 300 s no `capture_binary.rb`, 120 s no
`capture_html.rb` (e metade disso para o AJAX da tela). O relatório completo e a
exibição de um edital grande chegam lá. `--tempo-limite=<segundos>` troca o
limite nos dois scripts, e o `captura.json` registra o usado, em
`tempo_limite_s`.

```bash
bundle exec ruby $S/capture_binary.rb $LADO/bin_r1 $LADO/binarios_r1.txt --tempo-limite=900
```

- **Os dois lados usam o mesmo limite.** Com limites diferentes, a rota lenta sai
  com erro num lado só e parece regressão; o comparador dá `AVISO`, rota a rota.
  Recapturou com limite maior num lado, recapture a rota no outro com o mesmo; o
  limite é a única condição em que a recaptura pode diferir da base.
- **Aumente quando uma rota estourar, ou quando o `ms` do "antes" passar da metade
  do limite no binário ou de um quarto na tela**, cujo AJAX só tem metade do
  limite: o tempo da mesma rota varia entre rodadas, e o "depois" pode estourar
  sem ter piorado. O `ms` está no `results.json` e no `results_binary.json`.
- **Recapturar responde se o conteúdo é igual, não se ficou mais lento.** Compare
  também o `ms` dos dois lados e, havendo diferença, repita a medida antes de
  atribuí-la à versão.
- **O limite só muda para cima.** A rota que estoura é abandonada pelo script, e
  o servidor segue montando a página até o fim, com a memória dela ocupada: um
  limite curto não poupa nada e empilha pedidos pesados. Na réplica que divide
  máquina com a produção, alguns deles juntos tiram a produção do ar. Para ver o
  `ERRO` da opção funcionando, use uma rota leve.
- **Depois de um estouro, espere o pedido abandonado terminar** antes da próxima
  rota pesada: acompanhe no servidor a memória e os processos da aplicação da
  réplica. Rota pesada, uma por vez.
- **A rota seguinte à que estourou também pode sair com `ERRO`, ou lenta**,
  porque o servidor ainda está ocupado com a anterior. Recapture as duas, e não
  leia o `ms` da vizinha.

### Capturando por navegador

O default aqui é o **Chrome**, ao contrário da suíte: é o único que expõe
console e log de rede pelo WebDriver, e são esses os sinais mais baratos da
comparação. `SELENIUM_BROWSER=firefox` troca pelo Firefox em **todos** os
scripts desta pasta (o driver vem do `navegador.rb`); a suíte honra a mesma
variável, com o default invertido. O geckodriver vem pelo Selenium
Manager do `selenium-webdriver`; não há gem a acrescentar.

Quando vale: parte do que o Rails emite é contorno de bug de navegador — o
`autocomplete="off"` nos hidden é contorno de um bug do Firefox que sobrescrevia
o primeiro campo escondido da forma —, e só o navegador que tinha o bug acusa a
regressão. Um upgrade que mexe nesse tipo de coisa pede o "antes" e o "depois"
também em Firefox.

Duas regras:

- **Navegador contra o mesmo navegador.** Screenshot e estilo computado diferem
  entre os dois por natureza; capture cada navegador em diretório próprio
  (`$LADO/firefox/html`, por exemplo) e compare Firefox com Firefox. O
  `capture_html.rb` grava o navegador em `navegador.txt` ao lado do `papel.txt`
  — confira os dois antes de comparar: o comparador só os confere entre as pastas
  de um mesmo lado.
- **O Firefox não expõe console nem log de rede pelo WebDriver.** Nele
  `console_errors`, `broken_requests` e `failed_requests` saem **0 por falta de
  instrumento**, não por ausência de erro; o `navegador.txt` registra isso.
  Esses três sinais só votam na captura em Chrome. O **status HTTP** vota nos
  dois: sem log de performance a captura o lê da própria página
  (`PerformanceNavigationTiming#responseStatus`), então um 500 aparece igual.

## Como a comparação é feita

- **Texto de página** — hash do texto visível, com a faixa de versão do cabeçalho
  neutralizada. Datas **não** são normalizadas de propósito: mudança de formato
  de data é uma das regressões procuradas.
- **Screenshot** — PNG de página inteira, comparado pixel a pixel, porque texto
  igual não é tela igual: asset que sumiu, CSS que quebrou e layout deslocado não
  mudam uma letra do texto visível. A saída **agrupa as páginas pela bounding box
  da diferença**, e é assim que se lê: a string de versão está em toda página, na
  mesma posição, então ela vira um grupo único com quase tudo dentro — e o que
  divergiu por outro motivo sobra em grupo próprio, no topo (a ordem é por área).
  Espere a varredura inteira colapsar em poucas linhas; leia as de cima.
  Nenhuma coordenada fica escrita no script: neutralizar a faixa da versão por
  coordenada fixa quebraria com outro tema, zoom ou resolução.
  Antes da foto, e da leitura de texto, rede e console, a captura espera os
  `ready` da página e as imagens, estas com teto por página. Rota que estoura o
  teto sai com `imagens_pendentes` maior que zero no `results.json` e no aviso
  `IMAGEM PENDENTE`, ao fim da captura e na comparação: recapture-a (ver
  "Recapturando uma rota") antes de ler diferença de pixel nela.
- **PDF** — rasterizado em PNG por página. Comparar bytes não funciona: PDF
  embute data de criação, então o mesmo relatório gerado duas vezes já tem hash
  diferente.
- **XLSX** — descompactado; o diff é no XML interno, ignorando `docProps/core.xml`.
- **Status HTTP, erros de console e requisições que falharam** — de onde vêm os
  sinais mais baratos. Quebra de upgrade costuma ser 500, e asset faltando
  aparece como 404 de rede.

## Verifique o instrumento, não só o sistema

Um comparador quebrado também devolve "nenhuma diferença", e é o mesmo resultado
que "nada regrediu". As checagens abaixo separam os dois. As cinco primeiras valem
em toda rodada; as duas últimas, sempre que o instrumento for novo — lista de
rotas, navegador ou papel que nenhuma rodada anterior capturou, ou script de
captura ou de comparação alterado desde a última vez que passou por elas.

- **Contagem sem normalizar.** O `compare_html.rb` imprime quantas páginas
  diferem **sem** neutralizar o cabeçalho. Como as duas versões têm strings de
  versão diferentes, esse número tem que ser alto. Zero ali, junto com zero no
  resultado principal, é comparador quebrado.
- **Contagem por pixel.** Vale o mesmo: com duas versões diferentes, zero página
  alterada por pixel é o comparador, não o sistema. O `compare_binary.rb` tem
  checagem de sanidade própria para isso.
- **Sessão perdida.** Uma rota que caiu na tela de login grava **200** e casa
  perfeitamente entre "antes" e "depois" — passa por "sem diferença" sem nunca
  ter sido vista. O `capture_html.rb` avisa (`SESSAO PERDIDA`) comparando a URL
  final; se o aviso aparecer, aquelas rotas não valem como evidência.
- **Rota sem captura num dos lados é "não comparada", nunca igual.** Os
  comparadores acusam só parte disso: o `compare_html.rb` lista a rota que falta
  num dos `results.json` (`so no antes`, `so no depois`) e a que ficou sem PNG;
  o `compare_binary.rb`, só a que falta no "depois". O resto passa calado. Rota
  cuja navegação falhou nos dois lados grava texto vazio nos dois, e vazio casa
  com vazio; PDF ou planilha que não saiu em nenhum dos lados fica com zero
  artefatos nos dois, e o comparador não imprime linha nenhuma. Confira à mão,
  em cada par:

  ```bash
  ruby -rjson -e '
    a, b = ARGV.map { |f| JSON.parse(File.read(f)).to_h { |r| [r["route"], r] } }
    puts "so no depois: #{(b.keys - a.keys).join(", ")}"
    { "antes" => a, "depois" => b }.each do |lado, rotas|
      rotas.each_value do |r|
        puts "#{lado} #{r["route"]}: #{r["error"] || "0 artefatos"}" if r["error"] || r["artifacts"] == 0
      end
    end' $ANTES/bin/results_binary.json $DEPOIS/bin/results_binary.json
  ```

  O mesmo comando serve para `html/results.json` e `extra/results.json`, onde
  só o erro conta. No binário, toda resposta que não é 200 sai com zero
  artefatos, então o ruído conhecido aparece ali também. E rota que respondeu o
  mesmo erro nos dois lados comparou a página de erro, não a tela: fora do ruído
  conhecido, também é não comparada. Num lado com recaptura, passe ao comando o
  JSON da base: a rota acusada ali está resolvida só se a linha dela em
  `RECAPTURADAS` traz `(vale)` numa pasta seguinte; `(vale, com problema)` não
  resolve. O que não foi comparado entra no relatório, com o motivo.
- **Os `AVISO` do comparador** dizem o que ele não pôde conferir: pasta sem
  `captura.json` (rodada antiga) pode ser de captura interrompida, e pasta sem
  `versao.txt`, `papel.txt` ou `navegador.txt` pode ter sido feita em outra
  condição. Nessas, a conferência é sua. Eles saem no stderr: ao guardar a
  comparação em arquivo, use `2>&1`.
- **Toda diferença declarada tem de aparecer.** A lista de diferenças esperadas
  (passo 8 da `safe-refactor`; numa revisão, passo 2 da `revisar-pr`) é também
  checagem do instrumento. Diferença declarada que não aparece na comparação
  mostra que o instrumento não a alcança — não que a mudança ficou sem efeito.
  Antes de concluir, meça pelo caminho que alcança: rota acrescentada às listas
  nos dois lados, sonda da camada exploratória, e para widget ver "Zero diferença
  na estática não é evidência sobre widget".
- **Controle A/A.** Com instrumento novo, capture o "antes" duas vezes seguidas,
  no mesmo deploy e sem escrita entre elas (`$ANTES/aa/{html,extra,bin}` para a
  segunda), e compare as duas. Mesmo código, mesmo banco: o que diferir ali
  varia entre duas execuções idênticas, e toda diferença do mesmo tipo no A/B é
  suspeita até ser entendida. O esperado no A/A é pouco — `/reports` e
  `/versions`, que a captura alimenta (ver "Duas rotas divergem sempre"), e o
  rodapé com a hora de geração dos PDFs. As contagens de sanidade do
  `compare_html.rb`, que medem a troca de versão, caem para perto de zero, e ali
  isso é o correto. Qualquer
  outra diferença se corrige no instrumento ou entra em "Ruído conhecido" com a
  causa, antes de ler o A/B.
- **Diferença plantada.** Com instrumento novo, prove que o comparador acusa o
  que deve: duplique uma captura, plante uma diferença na duplicata e compare a
  original com ela, de modo que a plantada seja a única diferença que existe.
  `<rota>` é o nome de um arquivo qualquer de `html/txt/`, sem extensão, e
  `<doc>` um diretório de `bin/pages/` que tenha PNG:

  ```bash
  P=$ANTES-plantada; cp -R $ANTES $P
  echo "LINHA PLANTADA" >> $P/html/txt/<rota>.txt
  magick $P/html/png/<rota>.png -fill red -draw "rectangle 20,20 120,120" $P/html/png/<rota>.png
  magick $P/bin/pages/<doc>/p-000.png -fill red -draw "rectangle 20,20 120,120" $P/bin/pages/<doc>/p-000.png
  ruby $S/compare_html.rb   $ANTES/html $P/html
  ruby $S/compare_binary.rb $ANTES/bin  $P/bin
  rm -rf $P
  ```

  Passa quando o `compare_html.rb` acusa exatamente aquela rota em "texto
  diferente" e num grupo de pixel só dela, e o `compare_binary.rb` exatamente
  aquela página — e as contagens de `[sanidade]` saem 1, não altas, porque os
  dois lados são a mesma captura. A duplicata tem dado real — ela fica na pasta das
  capturas e sai ao fim.

## Camada exploratória (interativa) — o que a varredura estática não alcança

A comparação acima é um **retrato estático**: carrega a rota, tira foto, lê o
texto. Ela **não clica, não digita, não dispara AJAX e não escreve**. Passa longe
de coisas que um upgrade quebra e que só aparecem interagindo:

- **Formulários de escrita** (active_scaffold `new`/`edit` + salvar) — persistência,
  formato de data ao salvar, sanitização de HTML (loofah/rails-html-sanitizer).
- **`recordselect` sobre MariaDB** — a busca AJAX por associação executa
  `recordselect_patch.rb` (reabre `AbstractMysqlAdapter`) e a collation
  accent-insensitive; a suíte roda SQLite e **nunca toca esse caminho**.
- **Widgets JS** — datepicker/timepicker jquery-ui (assets), que a foto estática
  não exercita.
- **E-mail / Devise** — reset, confirmação, notificações. Ver as travas em
  "Regras de segurança".

Faça uma passada exploratória sempre que o upgrade mexer em asset (jquery-ui),
sanitizador, Devise, active_scaffold ou o adaptador MySQL. É complementar, não
substitui a estática.

O `probe_widgets.rb` desta pasta já cobre o caso mais comum: estilo computado de
CodeMirror, tema das listas, `record_select` e datepicker — a mesma medida nos
dois lados, num JSON por rodada.

```bash
EXPLORE_OUT=$ANTES/exploratorio ROTULO=antes bundle exec ruby $S/probe_widgets.rb
```

Comparar é diferenciar os dois JSON. Para medir o que ele não mede, acrescente
seção **e recapture os dois lados**: sonda alterada no meio da rodada mede o
instrumento, não a aplicação.

O `probe_widgets.rb` mede por amostra e força o bind. Quando o upgrade toca
`recordselect`, jquery-ui ou o active_scaffold, rode também o
`probe_campos_widgets.rb`: ele passa por todas as rotas de `routes_html.txt` e,
em cada formulário (`new` em página inteira, `Adicionar` e `Buscar` por AJAX),
digita um caractere em **todo** `record_select` e abre **todo** datepicker, sem
forçar nada e sem submeter.

```bash
EXPLORE_OUT=$LADO/campos ROTULO=antes CAMPOS_PULADOS=<lista> \
  bundle exec ruby $S/probe_campos_widgets.rb
```

**Cada seletor que responde 500 manda um e-mail de exceção de verdade** (ver
"Regras de segurança"). `CAMPOS_PULADOS` é o arquivo, opcional, com os campos que
a sonda não toca:

```
# <rota> <campo>, com o campo como sai em "name" no JSON da sonda
/rota record_campo_                    # issue #NNN
/rota record_campo__subform_1234567    # issue #NNN; o id numérico é ignorado
```

Uma linha por campo basta: ela vale no `new`, no `Adicionar` e no `Buscar`, onde
o mesmo campo sai como `search_campo`. Na rota que tem linha, a sonda desliga
também o foco automático do active_scaffold, que ao abrir o formulário já
consultaria o primeiro campo.

1. Rode **uma vez** no lado "antes", com a lista da rodada passada (o
   `campos_pulados_<ROTULO>.txt` dela) menos as linhas de issue fechada, ou sem
   lista se não houver rodada passada. Conte no log do servidor os 500 do
   intervalo dela. No JSON, os campos da rota com `dropdown_itens: 0` são os
   candidatos a cada 500.
2. Ponha na lista os que respondem 500 por defeito já conhecido, com a issue em
   comentário. 500 sem issue é achado: investigue-o antes de o pular.
3. Rode os dois lados com a **mesma** lista. A sonda a grava em
   `campos_pulados_<ROTULO>.txt`, ao lado do JSON: confira que as duas são iguais
   e que nenhum `AVISO` acusou linha que não casou com campo.

Campo com `pulado: true` no JSON entra no relatório como **não medido**.

Duas leituras do resultado:

- **`dropdown_itens: 0` não distingue busca vazia de busca que respondeu 500.**
  É a única sonda que faz a busca do `record_select` com termo, caminho que a
  suíte quase não exercita; conte os 500 do log do servidor no intervalo dela,
  nos dois lados, e compare a contagem por rota.
- **Os ids de subform mudam a cada carregamento**, então o nome do campo difere
  entre os dois JSON sem que nada tenha mudado. Neutralize os ids numéricos
  antes de diferenciar.

### Voltar e submeter — o bug que o `autocomplete="off"` contornava

O `probe_voltar_e_submeter.rb` mede o mecanismo do bug de navegador que fez o
Rails pôr `autocomplete="off"` em todo hidden (e que o 8.1 deixou de emitir):
abre o formulário de login, navega para outra página, **volta**, compara os
hidden antes e depois, e submete com e-mail inexistente — nada grava (trackable
só grava em sucesso) e nada trava (lockable conta por conta, e a conta não
existe). Repete `n` vezes porque o bug era esporádico.

```bash
EXPLORE_OUT=$LADO/voltar SELENIUM_BROWSER=firefox bundle exec ruby $S/probe_voltar_e_submeter.rb 10
EXPLORE_OUT=$LADO/voltar bundle exec ruby $S/probe_voltar_e_submeter.rb 10   # Chrome, controle
```

Lê-se `alterados` (quantas voltas mudaram um hidden) e `reacoes`: a normal é a
recusa de credencial do Devise; `token_invalido` é a mensagem
`errors.invalid_form_token`, e cada uma dessas também **mandou e-mail de
anomalia** pelo `expired_session`. A resposta do POST chega depois do submit:
a sonda espera a mensagem aparecer antes de ler, senão mede a página anterior.

### Estado que atravessa requisições

A varredura estática carrega cada rota do zero, então **nada nela mede sessão**:
filtro, ordenação e página que se perdem entre uma requisição e a seguinte
passam pelas rotas todas sem um pixel de diferença. O `probe_sessao.rb` cobre
isso na tela de Turmas — filtra, pagina, ordena e volta à lista, na mesma sessão.

```bash
EXPLORE_OUT=$LADO/sessao bundle exec ruby $S/probe_sessao.rb
```

Três coisas que essa medida ensina, e que valem para qualquer sonda de sessão:

- **É a TROCA de filtro que mede.** Sob um filtro só, a página 2 sai correta
  mesmo com a sessão quebrada, porque a busca guardada ainda é a certa. Uma
  sonda que filtra uma vez e pagina devolve verde sempre.
- **A primeira busca da sessão é privilegiada**, então a sonda abre sessão nova
  antes de medir. Sem isso, quem congela é a busca que a própria descoberta de
  dados fez, e as duas rodadas medem coisas diferentes.
- **Zero linhas não é veredito.** Lista vazia pode ser "o filtro não pegou" ou
  "o servidor está filtrando outra coisa". A sonda lê o `data-search` da faixa
  de filtro do active_scaffold — o ano que o **servidor** diz estar aplicando —
  e é esse campo, não a contagem, que se compara entre os dois lados.

O relatório traz, por passo, `ano_filtrado_pelo_servidor` e `filtro_correto`.
Comparar é diferenciar os dois JSON.

### Tokens de inscrição na sessão

O `probe_tokens_admissao.rb` mede a outra ponta do estado que atravessa
requisições: a inscrição só abre no navegador que a recuperou com o código, e a
prova é o token guardado na sessão.

```bash
SAPOS_PROCESSO_TOKENS_NOME='<nome do processo>' SAPOS_PROCESSO_TOKENS_URL=<simple_url> \
  EXPLORE_OUT=$LADO/tokens bundle exec ruby $S/probe_tokens_admissao.rb
```

O processo tem ao menos duas candidaturas; o mesmo nos dois lados.

**Com o reCAPTCHA ligado ela não mede nada na cópia, e isso é esperado:** a
homologação roda em ambiente *production*, onde `should_use_recaptcha` é true,
e o `#find` valida o reCAPTCHA antes de procurar a inscrição. Selenium headless
não passa, nenhum token entra na sessão, e a sonda **recusa a medida** em vez
de reportar "desviou em tudo" — que se leria como defeito da aplicação. Para
medir de verdade, desligue o reCAPTCHA pelo tempo da medida (ver "Exercício de
e-mail da inscrição").

### Exercício de e-mail da inscrição, com o reCAPTCHA desligado por um momento

A pré-inscrição, a entrada com o código e a recuperação passam pelo reCAPTCHA,
que o Selenium headless não vence. Para exercitá-las pela tela — e com elas a
troca de e-mail confirmada por link —, o reCAPTCHA é desligado **só na instância
de homologação e só enquanto o exercício roda**. O exercício escreve na cópia e
manda e-mail: vem **depois** da captura do lado "depois". Só a pré-inscrição de
teste (os blocos 1 e 3 abaixo, com o `pre` no meio) entra antes de uma captura,
na passada de escrita de cada lado, e sai antes da foto.

As variáveis e funções que os três blocos usam. Shell novo não as tem: repita este
bloco no começo dele.

```bash
setopt interactive_comments
set -a; source ~/.sapos_staging_env; set +a
S=.claude/skills/homologacao
export EXPLORE_OUT=<pasta do lado>/email      # fora do repositório
eh_staging() { [[ $SAPOS_STAGING_APP_USER == *staging* ]] || { echo "APP_USER sem 'staging': $SAPOS_STAGING_APP_USER" >&2; return 1; }; }
na_instancia() { eh_staging || return 1
  ssh -n "$SAPOS_STAGING_SSH" "sudo -i -u $SAPOS_STAGING_APP_USER bash -lc \"cd $SAPOS_STAGING_APP_DIR && $1\""; }
runner() { eh_staging || return 1
  ssh "$SAPOS_STAGING_SSH" "f=\$(mktemp /tmp/r.XXXXXX.rb); chmod 644 \$f; cat > \$f; \
  sudo -i -u $SAPOS_STAGING_APP_USER bash -lc \"cd $SAPOS_STAGING_APP_DIR && bundle exec rails runner \$f $2\"; \
  rc=\$?; rm -f \$f; exit \$rc" < "$1"; }
exercicio() { bundle exec ruby $S/exercicio_email_inscricao.rb "$@"; }
```

O segundo argumento do `runner` passa pelo shell do servidor: espaço o parte em
dois, e `$`, crase e aspas são interpretados lá. Passe só endereço de e-mail ou
palavra simples.

**Bloco 1: desligar o reCAPTCHA e destravar o e-mail para o endereço de teste.**
Só siga com `DESTRAVADO` na tela; sem ele, faça o bloco 3 e procure a causa. O
bloco que para sem nem mostrar a linha `should_use_recaptcha = false` não achou o
que trocar no `production.rb`.

```bash
na_instancia "sed -i 's/should_use_recaptcha = true/should_use_recaptcha = false/' config/environments/production.rb && grep 'should_use_recaptcha = false' config/environments/production.rb && touch tmp/restart.txt" &&
  runner $S/trava_email.rb <endereço de teste> &&
  bundle exec ruby $S/conferir_redirect_email.rb destravada &&
  echo DESTRAVADO
```

**Bloco 2: os passos, um de cada vez**, lendo o código e o link na caixa de teste
entre um e outro.

```bash
exercicio pre       <edital> "ZZ-TESTE-HOMOLOG Candidata" zz-teste-homolog-a@example.com
exercicio enviar    <edital> zz-teste-homolog-a@example.com <código>
exercicio enviar    <edital> zz-teste-homolog-a@example.com <código> zz-teste-homolog-b@example.com
exercicio desistir  <edital> zz-teste-homolog-a@example.com <código>
exercicio confirmar "<link do pedido desistido>"
exercicio enviar    <edital> zz-teste-homolog-a@example.com <código> zz-teste-homolog-b@example.com
exercicio confirmar "<link do pedido novo>"          # e de novo: o link vale uma vez
exercicio abrir     <edital> zz-teste-homolog-a@example.com <código antigo>
exercicio abrir     <edital> zz-teste-homolog-b@example.com <código novo>
exercicio recuperar <edital> zz-teste-homolog-b@example.com
```

**Bloco 3: desfazer, nesta ordem, e conferir pela tela.** Os três primeiros
comandos rodam todos, mesmo que um falhe. O bloco só está feito com `LIMPEZA FEITA`
e `TRAVAS REPOSTAS` na tela e o `git status` dele sem o `production.rb`; até lá,
repita-o antes de capturar, de fechar o edital ou de fazer deploy. `LIMPEZA
FALHOU` deixa a inscrição de teste na cópia, e ela aparece na captura.

```bash
runner $S/trava_email.rb VAZIA
na_instancia "git checkout -- config/environments/production.rb && git status --short && touch tmp/restart.txt"
runner $S/limpa_exercicio_email.rb && echo "LIMPEZA FEITA" || echo "LIMPEZA FALHOU"
bundle exec ruby $S/conferir_redirect_email.rb travada &&
  curl -s "$SAPOS_STAGING_URL/admissions/<edital>" | grep -q g-recaptcha &&
  echo "TRAVAS REPOSTAS" || echo "TRAVAS NAO REPOSTAS: a trava de e-mail ou o g-recaptcha"
```

**Confira a trava sempre com o estado esperado** (`travada` ou `destravada`): o
`conferir_redirect_email.rb` sai 0 só quando a cópia está nele, e erro de uso,
login recusado ou script não encontrado sai com outro código. Sem o argumento ele
serve para ler o estado, na linha que imprime: ali o código 1 é "destravada", e é
também o do Ruby que não achou o script.

`<edital>` é o endereço (`simple_url`) de um processo **aberto**; a cópia
costuma ter algum sem inscrição nenhuma, que é o melhor exemplar
(`Admissions::AdmissionProcess.open`).

O que cada passo tem de mostrar: a pré-inscrição avisa para onde o código foi,
sem exibi-lo; o primeiro envio diz "realizada"; o envio com outro endereço
deixa a troca **pendente** — a mensagem de confirmação vai ao endereço novo
sem o código, e o e-mail e o código de antes seguem valendo; a desistência mata
o link; confirmado o pedido novo, o código renovado (mesmo identificador) vai
**só** ao endereço novo, o link não vale uma segunda vez, o código antigo não
abre com nenhum dos dois endereços, e a recuperação entrega pelo endereço novo
e não acha a inscrição pelo antigo.

- **O `deploy.sh` guarda a modificação local em stash e a repõe.** reCAPTCHA
  desligado e esquecido atravessa o deploy seguinte. O desfazer é o `git
  checkout` do arquivo, conferido pelo `git status` e pela tela — não "o
  próximo deploy conserta".
- **O e-mail demora de 20 s a mais de 1 min para aparecer na busca.** Espere 30 s
  e repita a busca, até 5 min, antes de concluir que ele não saiu. Passado o
  teto, confira nesta ordem: o aviso que o passo imprimiu (a tela diz quando o
  sistema não está enviando), a trava (`conferir_redirect_email.rb destravada`) e
  o log do servidor:

  ```bash
  na_instancia "grep -aE 'Notif|redirect_email' log/production.log | tail -20"
  ```

  `is empty. Stoping process` é a trava fechada. `Notifying:` sai nos dois casos, e
  a linha antes dela diz qual: depois de `Notification not delivered`, que traz o
  motivo, a entrega falhou; depois de `### Notification ###`, a aplicação
  entregou, e o atraso está no servidor de e-mail ou na caixa.
- **Vale o código, ou o link, da última mensagem da conversa.** Cliente de e-mail
  que agrupa por assunto junta na mesma conversa o código deste lado, o do outro
  e o de rodadas anteriores, e o segundo pedido de troca com o primeiro; o resumo
  da busca pode mostrar qualquer um. Abra a conversa inteira e compare com a linha
  `ENVIANDO as <hora>` do passo: a mensagem certa é do mesmo minuto ou posterior.
  Se todas forem anteriores, ela ainda não chegou.
- **A linha `DESFECHO` do `enviar` diz o que houve com o envio:**
  - `ACEITO PELO SERVIDOR`: gravou; o aviso logo abaixo traz a mensagem da tela.
  - `BARRADO PELO NAVEGADOR`: nada saiu da página. A lista nomeia cada campo que
    falta ou está errado, com o motivo, mas pode ser parcial: a validação própria
    do SAPOS para no primeiro campo que reprova, e o seguinte só aparece depois de
    corrigido aquele. Costuma ser campo que a sonda não soube preencher.
  - `RECUSADO PELO SERVIDOR`: o navegador deixou passar e o servidor não gravou.
    A lista traz os motivos, e saiu um e-mail de exceção (ver "Regras de
    segurança"). É achado: navegador e servidor discordam.
  - `RESPONDIDO COM ALERTA`: leia o aviso. Ou nada foi gravado (processo fechado,
    por exemplo), ou gravou e a mensagem não saiu.
  - `ERRO DO SERVIDOR`: resposta HTTP 4xx ou 5xx. É achado; o motivo está no log.
  - `SEM RESPOSTA` (60 s) e `INDEFINIDO`: não medido; a linha diz onde olhar. Sem
    resposta, o envio pode ter sido gravado depois: confira na lista.

  `formulario aberto, ainda sem preencher: N campo(s)` vem antes do envio e é só
  a contagem do que falta preencher.
- **O código vem no resumo da mensagem e o link no corpo.** A sonda os mascara
  no que imprime; não os copie para relatório, issue ou PR.

Duas coisas que a sonda carrega e que valem para qualquer medida de autorização:

- **O controle vem primeiro.** Abrir a inscrição *sem* ter recuperado nada tem de
  ser negado; se não for, a sonda recusa a medida em vez de seguir.
- **A negação não tem elemento de alerta.** A mensagem sai no corpo da página,
  sem classe de alerta nenhuma — um seletor `.alert` devolve false sempre, e a
  sonda concluiria "abriu" mesmo com a tela negada. O que decide é a URL: negado,
  o controller manda para `/admissions`.

**Não imprima a URL de recusa do `#find`:** ela devolve token e e-mail do
candidato na query string.

### Medir por leitura o que o formulário exige

Nem toda pergunta sobre formulário precisa de escrita. O que a página **exige de
quem preenche** está no HTML renderizado, e se lê sem submeter nada — o que torna
a medida repetível nos dois lados, em qualquer ordem, sem restaurar banco. É o
que o `probe_formulario.rb` faz sobre a candidatura.

```bash
EXPLORE_OUT=$ANTES/leitura bundle exec ruby $S/probe_formulario.rb        # descobre os registros
EXPLORE_OUT=$DEPOIS/leitura bundle exec ruby $S/probe_formulario.rb 859   # ids escolhidos
```

**No "depois", passe TODOS os ids que o "antes" mediu**, não só o exemplar
principal. Sem id a sonda redescobre os registros e mede um conjunto diferente;
o diff então acusa registro que existe de um lado só, e isso é o instrumento
falando, não a aplicação. Os ids medidos estão no JSON do "antes".

A medida central é a **divergência entre duas obrigatoriedades que se confundem**:
o `<li>` ganha a classe `required` quando a *configuração do template* pede o
campo; o atributo no input é o que o *navegador* exige. Campo que a configuração
pede e o navegador não exige passa da tela para o servidor e volta recusado. Ler
só o atributo não distingue isso de campo opcional.

Três coisas que essa leitura ensina, e valem para qualquer sonda de formulário:

- **Compare por grupo, não por input.** Campo composto — cidade/estado/país,
  rua/número — é um campo com três inputs e um `required` só, por desenho. Input
  a input, os outros dois aparecem como defeito. O grupo está coberto se
  **qualquer** input dele exigir.
- **Registro que não tem o caso não serve de exemplar.** Campo de arquivo que não
  é obrigatório na configuração não demonstra nada sobre `required` em campo de
  arquivo, por mais arquivo que tenha gravado. Escolher o registro é parte da
  medida, não preliminar dela.
- **Página que não montou o formulário devolve lista vazia**, e zero se lê como
  "nada exigido" em vez de "não medi". Recuse a medida e registre o que havia na
  página. Na cópia, a maioria das candidaturas cai nisso e a causa é uma só: o
  parcial devolve a string `Acesso inválido` quando o processo está com
  `staff_can_edit` desligado. É desenho — escolha outra candidatura.

**Nem toda exigência é o `required` do HTML5**, e a leitura sozinha não distingue.
Parte dos campos é barrada por função registrada em `customFormValidations`, que
o `apply/edit.html.erb` roda na submissão. Ler o atributo e concluir "ninguém
exige" acusa esses campos de um defeito que não têm. O que a leitura consegue
dizer é se *existe* validação própria no grupo — a fonte da função referencia os
elementos por id —, não o que ela verifica. Duas medidas para não refazer:

- **Radio confere presença**: quando o campo é obrigatório, o parcial registra
  validação que reprova se nada estiver marcado. Está coberto.
- **Arquivo não confere presença**: a validação dele checa tamanho e extensão, e
  retorna vazio quando não há arquivo. Campo de arquivo obrigatório sem `required`
  e sem arquivo gravado é lacuna de verdade, não campo coberto.

Campo de arquivo **com** arquivo gravado sem `required` é o esperado: o navegador
não pré-preenche input de arquivo, e marcar `required` ali trava a submissão
inteira em silêncio. A exigência fica no servidor.

O **texto** das mensagens dessas validações também se lê sem submeter, e é o
que o `probe_mensagens_validacao.rb` faz: na edição com override, liga os
toggles só no navegador, monta o estado que reprova cada validação (data
inválida, radio e checkbox desmarcados, arquivo grande e depois de extensão
estranha), chama as funções e lê a mensagem de cada campo, junto com os erros
de console ao carregar a página. Use quando a mudança tocar o JavaScript dos
parciais de `filled_form/edit` — script de campo que quebra ao carregar aparece
ali, e em nenhuma foto. Passe no "depois" os mesmos ids do "antes"; só as
candidaturas de processo com `staff_can_edit` montam o formulário.

### Submeter o formulário, que é o que a leitura não alcança

Ler prova o que a página **exige**; só submeter prova o que ela **faz**. O
`probe_submissao.rb` preenche o formulário público de candidatura inteiro,
deixa **um** campo em branco e tenta enviar — medindo se o navegador barra e em
qual campo.

O formulário só abre com o código de uma inscrição. Antes da sonda, desligue o
reCAPTCHA e destrave o e-mail (ver "Exercício de e-mail da inscrição") e comece
uma pré-inscrição de teste; o código chega na caixa de teste. Cada
`--confirmar` gasta uma.

```bash
bundle exec ruby $S/abrir_processo_seletivo.rb abrir 5
export SAPOS_PROCESSO_URL=<simple_url do 5>
export SAPOS_INSCRICAO_EMAIL=zz-teste-homolog-a@example.com
EXPLORE_OUT=$OUT bundle exec ruby $S/exercicio_email_inscricao.rb pre \
  $SAPOS_PROCESSO_URL "ZZ-TESTE-HOMOLOG Candidata" $SAPOS_INSCRICAO_EMAIL
```

Espere o código e tire-o da última mensagem, como no exercício de e-mail:

```bash
export SAPOS_INSCRICAO_CODIGO=<código recebido>
EXPLORE_OUT=$OUT bundle exec ruby $S/probe_submissao.rb              # só o bloqueio, não escreve
EXPLORE_OUT=$OUT bundle exec ruby $S/probe_submissao.rb --confirmar  # submete e apaga o que criou
```

Agora o bloco 3 do exercício, com o edital ainda aberto: o g-recaptcha que ele
confere só aparece assim, e o `limpa_exercicio_email.rb` apaga também as
mensagens. Com `LIMPEZA FEITA` e `TRAVAS REPOSTAS` na tela, feche:

```bash
bundle exec ruby $S/abrir_processo_seletivo.rb fechar 5
```

As sondas que dependem de processo seletivo não têm processo padrão — ele é
dado da instalação — e param pedindo a variável quando ela falta.

O modo padrão não cria nada e já serve de regressão barata: obrigatório que
deixou de ser exigido no cliente aparece como **não bloqueou**, ou como bloqueio
num campo diferente do esperado — por isso o relatório traz `barrou_no_alvo`, e
não só `bloqueou`.

**Sair do formulário não é ter gravado.** Recusa, alerta e página de erro também
trocam a página. O relatório traz em cada fase o `desfecho` (os mesmos do
exercício de e-mail: `barrado`, `aceito`, `recusado`, `alerta`, `erro`,
`sem_resposta`, `indefinido`) e, na fase 2, o `envio_gravado`, relido na lista
administrativa: a linha da pré-inscrição com a data de inscrição preenchida.
`criou` só é verdadeiro com as duas provas, `aceito` e `envio_gravado`.

Três medidas que custam uma rodada cada:

- **A busca do active_scaffold é por campo: `?search[name]=`.** Um `?search=`
  solto não filtra nada e devolve a lista inteira, que se lê como "não achei".
- **A lista padrão de candidaturas vem filtrada.** Registro recém-criado pode
  não aparecer nela; procure pelo marcador `ZZ-TESTE-HOMOLOG`, não pela lista.
- **O `--confirmar` apaga toda candidatura com o marcador, não só a que ele
  criou.** Cenário próprio da rodada que leve `ZZ-TESTE-HOMOLOG` no nome da
  candidatura é montado depois dele, ou some na limpeza.
- **O campo de foto aceita só jpg.** Mandar pdf nele reprova na validação
  própria, com mensagem nomeando o campo — e o relatório acusa um bloqueio que é
  do instrumento, não do sistema.

**Antes de escrever sonda para uma correção que veio de fora, prove que o caminho
dela executa aqui.** Procure a chamada, a configuração que a liga, a condição que
a guarda — e confirme que o padrão existe em algum lugar do projeto, porque busca
vazia não é evidência. Sonda para caminho inalcançável devolve "sem diferença", e
isso se lê como "não regrediu": é pior do que não medir, porque consome a rodada e
entrega falsa garantia. Correção que não alcança este sistema entra no relatório
como tal, sem instrumento.

O `explore_common.rb` desta pasta é o ponto de partida para sonda nova: sobe o
Chrome headless, loga lendo as mesmas env vars da captura e dá helpers de
screenshot, de erro na tela e de erro de console. Sonda que abre a página da
inscrição grava por `grava_json`, imprime por `mascara_codigo` e chama
`mascara_codigo_da_inscricao` antes da foto: o código está no endereço da página,
e por ele nas mensagens de console. As de exceção já saem mascaradas.
Escreva os passos da rodada como scripts curtos
ao lado dele, apontando `EXPLORE_OUT` para o diretório da rodada — os
screenshots contêm dado real e não podem cair no repositório. A extensão do
Chrome pode estar indisponível; Selenium headless + screenshots avaliadas por
visão contorna isso.

A sonda não força a recusa no servidor (zerar a validação do navegador e
enviar mesmo assim): ela manda o e-mail de exceção (ver "Regras de
segurança").

Regras da passada: só `new`/`edit` **sem salvar** onde der; a única escrita
persistida é em tabela de apoio com rótulo `ZZ-TESTE-HOMOLOG`, apagada ao fim;
e-mail só com a trava `redirect_email` conferida.

**Chame `switch_role!` no início de toda sonda.** O papel ativo atravessa
execuções tanto aqui quanto na captura, e a captura do aluno costuma ser a
última — a sonda seguinte navega como aluno e não acha link de edição nenhum. O
sintoma mente: parece "a tela sumiu", não "papel errado".

**Chegue à tela como o usuário chega.** Navegar direto para a rota de uma ação do
active_scaffold monta a tela sem o link de ação que o JS dela procura, e o script
estoura sozinho (`find_action_link(...)` devolve `undefined`). O erro é da sonda e
some quando se clica a ação a partir da lista.

**Drene o log de console entre fluxos** (ler é que drena). Um fluxo que sai pelo
caminho de erro sem ler o console empurra os próprios erros para o relatório do
fluxo seguinte, que os reporta como se fossem da tela dele.

**Booleano do active_scaffold se lê no `checked`, nunca no campo oculto.** A
lista renderiza cada booleano como o par do Rails — um `input[type=hidden]` com
valor `0` mais um `input[type=checkbox]` —, então o oculto vale `0` em **toda**
linha, marcada ou não. Ler o oculto responde "nenhum registro tem a flag" para
qualquer coluna, e o falso negativo parece medida: leva a criar na cópia um
caso que ela já tinha. O `innerText` da célula também não serve — vem vazio nos
dois estados.

**Conte elementos dentro do container, não por padrão de nome.** Um seletor por
nome que não casa devolve sempre o mesmo número: a medida fica idêntica nos dois
lados e cega a qualquer regressão. Meça algo que **mude** quando você mexe na
tela, e confira que mudou, antes de confiar na comparação.

### Passada de escrita — obrigatória quando a rodada precede uma release

A comparação inteira é de leitura: ela prova que as telas continuam iguais, e não
prova que **salvar** continua funcionando. A skill `release` exige essa passada
antes de lançar; **faça-a como parte da rodada, sem esperar pedido.**

**Rode nos dois lados, como tudo o mais.** Um só lado responde "salvar funciona
agora?", que é portão de release; os dois respondem "a mudança quebrou o salvar?",
que é a pergunta desta skill. Sem o lado "antes", ciclo que falha é ambíguo — pode
já estar assim —, e é exatamente essa ambiguidade que a rodada existe para
eliminar.

Onde ela entra na ordem: **antes da captura de cada lado** (passos 2 e 6), e
nunca entre a captura "antes" e a "depois". Cada lado termina a passada como
começou — foto que sobe e sai, candidatura criada e apagada, travas repostas —,
e as capturas dos dois lados enxergam a mesma coisa. O rastro que sobra é linha
em `/versions` e `/reports`, que já divergem sempre por causa da própria
varredura.

O formulário público só abre com o código que chega por e-mail. Por isso cada
lado destrava o e-mail para o endereço de teste, desliga o reCAPTCHA e começa
uma pré-inscrição (o `--confirmar` a gasta: são duas na rodada), e repõe tudo
**antes da captura e do deploy seguinte**. Com a trava ligada o código não chega
e a sonda para sem medir.

```bash
# passo 0: o valor VIVO de redirect_email (ver "Regras de segurança"). Fora de
# "travada" a escrita não roda: AUSENTE é PERIGO e vai ao mantenedor; com endereço,
# feche a trava (trava_email.rb VAZIA) e repita. Roda também com a conta de papel
# único que a reimportação deixa, então vem antes do preparar_aluno_de_teste.rb.
# LADO=$ANTES antes de capturar o antes; LADO=$DEPOIS antes de capturar o depois.
bundle exec ruby $S/conferir_redirect_email.rb travada &&
  EXPLORE_OUT=$LADO/escrita bundle exec ruby $S/probe_escrita.rb   # diagnóstico, não escreve
```

Leia o relatório do diagnóstico antes de seguir: ele diz se a candidatura escolhida
tem o caso que se quer medir. Então o ciclo de foto e o formulário público:

```bash
bundle exec ruby $S/conferir_redirect_email.rb travada &&
  EXPLORE_OUT=$LADO/escrita bundle exec ruby $S/probe_escrita.rb --confirmar

# formulário público, com os blocos das seções citadas:
#   a. destravar: bloco 1 de "Exercício de e-mail da inscrição" (termina em DESTRAVADO)
#   b. OUT=$LADO/submissao_escrita e o bloco de "Submeter o formulário", inteiro:
#      ele repõe as travas (bloco 3 do exercício) antes de fechar o processo

diff $ANTES/escrita/probe_escrita.json $DEPOIS/escrita/probe_escrita.json
diff $ANTES/submissao_escrita/probe_submissao.json $DEPOIS/submissao_escrita/probe_submissao.json
```

A passada de cada lado termina quando o bloco 3 termina: `LIMPEZA FEITA`, `TRAVAS
REPOSTAS` e o `git status` sem o `production.rb`. O
`limpa_exercicio_email.rb` do mesmo bloco apaga também as mensagens da
pré-inscrição e do envio, que senão ficam em `notification_logs`.

Numa rodada em que o lado "antes" não foi corrido — porque a versão antiga já saiu
do ar, por exemplo —, a passada no lado novo ainda vale como portão de release.
Só não a leia como comparação: falha ali exige conferir a versão anterior antes de
culpar a mudança.

O que cada um cobre, e o que ler no relatório:

- `probe_escrita.rb --confirmar` — formulário administrativo com upload
  CarrierWave sobre o aluno de teste: sobe foto, salva, confere, remove, salva,
  confere. O veredito é `voltou_ao_estado_inicial: true`, com
  `upload_persistiu` e `remocao_persistiu` verdadeiros. Falso em qualquer um
  deles é caminho de escrita quebrado, não ruído. No `diff` dos dois lados, a
  linha de `validacoes_proprias_reprovando` difere sempre, pelo id sorteado
  (`filledform-<n>`); qualquer outra linha é achado.
- `probe_submissao.rb --confirmar` — formulário público de candidatura de ponta
  a ponta: `criou: true` na fase 2 **e** `restantes com o marcador: 0` na limpeza.
  O zero sozinho não aprova: envio que deu erro também se limpa. Com `criou:
  false`, o `desfecho` e o `envio_gravado` dizem o que faltou, e a passada está
  reprovada até se saber por quê.
  **Resíduo na cópia é defeito da rodada**, não da aplicação: se sobrar
  registro com o marcador, apague antes de seguir. A limpeza pela tela apaga a
  candidatura, mas não o formulário preenchido dela — a candidatura só faz
  `belongs_to` dele, sem `dependent`, e a tela de formulários não tem exclusão.
  Por isso a sonda apaga o formulário órfão no servidor (`rails runner` por
  ssh, com as três variáveis do servidor), e a linha
  `formularios orfaos com o marcador` tem de dizer `restantes 0`. `NAO
  VERIFICADO` deixa um formulário de ~50 campos para trás a cada rodada, e a
  contagem de `/filled_forms` e `/filled_form_fields` passa a divergir entre as
  fotos.
- `probe_salvar_candidatura.rb <ids>` — quando a mudança toca o salvar da
  edição de candidatura (`assign_form`, formulários de fase, validação de
  `FilledFormField`). Salva a edição com override **sem mudar valor**, uma vez
  com os formulários desligados e outra com o de inscrição ligado, e lê o estado
  pela tela de exibição antes e depois. Compara-se `resultado` e `estado_mudou`
  entre os lados. "Barrado no navegador" com o formulário de inscrição ligado
  costuma ser dado real: campo com `required` nativo vazio, que o candidato
  deixou em branco antes de o template passar a exigir.

De e-mail, a passada prova só que o código da pré-inscrição chega. Troca de
endereço, recuperação do código, carta, Devise e notificações pedem exercício
próprio, quando a mudança tocar Devise, `lib/notifier.rb`, template de mensagem
ou a entrega. Nos dois casos valem as "Regras de segurança": o valor vivo de
`redirect_email` conferido antes, e a variável destravada só pelo tempo do
exercício, fora do horário da `maintenance:run`.

### Zero diferença na estática não é evidência sobre widget

Widget que só existe depois de um clique **não está na foto** — nenhuma rota da
varredura abre um calendário. Um datepicker pode trocar de tema por inteiro e
passar pelas rotas todas sem um único pixel de diferença.

Então, quando a mudança toca asset de widget (jquery-ui, datepicker, timepicker,
record_select, CodeMirror), a estática **não vota**: ela cobre status, texto e
layout de página, outra coisa. A regressão só aparece na camada exploratória,
medindo estilo computado do widget aberto.

E cuidado com a sonda que **força** o widget a existir — vincular o datepicker à
mão (`jQuery('._param_type_date').datepicker()`) contorna um bind automático que
falhou e mede o tema, mas **não** mede se o widget aparece para o usuário. São
duas regressões diferentes, e forçar o bind esconde a segunda. Quando precisar
forçar, registre o que ficou por medir em vez de deixar a homologação parecer
completa.

## Preparando o ambiente para o papel de aluno

**O banco de homologação é regerado por dump de produção de tempos em tempos.**
Todo dado inserido por uma rodada some nessas horas, e com ele as rotas do
`routes_aluno.txt`, que deixam de responder. Trate esse conjunto como algo a
**refazer**, não a preservar: rodar
`preparar_aluno_de_teste.rb --confirmar` recria o que faltar, deixa em paz o que
existe, e imprime as linhas prontas para o `routes_aluno.txt` — os ids mudam a
cada regeração. Rodar sem necessidade não custa nada.

O script cobre o conjunto inteiro, na ordem certa, e confere cada etapa. Ele
exige a conta de captura e aborta sem ela, em vez de confiar em quem executa: é
a existência dela que arma a trava descrita adiante. Se o processo de cópia não
a recria, crie-a antes de rodar o script.

As telas do aluno precisam de três coisas que a cópia de produção não traz
prontas. **A ordem não é indiferente.**

1. **Criar o aluno**, com rótulo `ZZ-TESTE-HOMOLOG` no nome (é por ele que a
   limpeza varre depois) e **o e-mail da conta de captura**.
2. **Editar a conta de captura**: *acrescentar* o papel Aluno — nunca trocar, sem
   o de Administrador a própria captura perde acesso — e associá-la ao aluno.
3. **Só então criar a matrícula**, com Tipo de Matrícula que tenha "Com usuário"
   marcado (hoje é `Regular`); sem isso o `_valid_enrollment` nega o acesso do
   próprio aluno.

**Por que essa ordem e não outra:** o `after_create` da matrícula chama
`Enrollment#create_user!`, que faz `User.invite!` com o e-mail do aluno. Se esse
e-mail já pertence a alguém, o `invite!` levanta e o `rescue` faz
`User.where(email: ...).destroy_all` — **apagaria a conta de captura**. Com o
aluno já tendo usuário, `should_have_user?` → `can_have_new_user?` → `has_user?`
corta antes de chegar lá. E `has_user?` já é verdadeiro pela simples existência de
um usuário com aquele e-mail, o que torna o passo 1 a primeira trava.

O combo de troca de papel só aparece depois do passo 2 (ele exige dois papéis);
é ele que o `--role` do `capture_html.rb` usa.

### Se precisar do formulário público de inscrição

A cópia não tem processo seletivo aberto, e o processo novo tem também o início
no futuro. O `abrir_processo_seletivo.rb abrir` guarda as datas originais e
abre; o `fechar` as restaura e confere o que gravou.

O formulário só abre com o código de uma inscrição: comece uma de teste (ver
"Submeter o formulário") e deixe intactas as de candidato real.

### Se não houver período de inscrição aberto

A tela `/enrollment/:id/enroll/:ano-:semestre` redireciona com "o período de
inscrições fechou" quando nenhuma janela está aberta, e `/enrollment/:id` aparece
sem a parte de inscrição. **Confira antes** em *Disciplinas → Quadros de
Horários* se o último quadro cobre a data de hoje; se cobrir, não crie nada.

Se não cobrir, `abrir_quadro_de_horarios.rb` cria um com as janelas abertas:

```bash
bundle exec ruby $S/abrir_quadro_de_horarios.rb 2026 2              # simulação
bundle exec ruby $S/abrir_quadro_de_horarios.rb 2026 2 --confirmar  # cria
```

Ele recusa duplicar quadro do mesmo ano/semestre, e escalona as janelas (a
principal fecha primeiro, depois a de inserção, depois a de remoção) para que a
captura consiga exercitar tanto a inscrição quanto o período de ajustes.
**Abrir período dá assunto à rake task de notificações** — confira o
`redirect_email` antes, na tabela verdade abaixo.

## Dirigindo a interface por Selenium

- **O `record_select` não filtra com `send_keys` de uma vez.** A requisição sai
  como `.../browse?search=` **vazia** e a lista volta sem filtro — e o primeiro
  item dela é outro registro, então clicar no primeiro associa o **errado**, em
  silêncio. Digite caractere a caractere (`each_char` com ~0,3 s) e espere o item
  aparecer antes de clicar. Vale para qualquer script Selenium sobre o SAPOS.
- **A busca do active_scaffold fica atrás do link "Buscar"**; só depois de clicar
  nele existe o campo (`input[name='search']`, id `as_<recurso>-search-input`).
- **`execute_script` derruba o chromedriver na tela de novo Quadro de Horários**
  (medido duas vezes seguidas). Nas telas com datepicker, prefira
  `find_element` e `page_source` a JS injetado.
- **O "Remover" do subform não marca para destruição: ele apaga a linha.** O link
  tira o `<tr>` do DOM e não deixa nenhum input `_destroy` — a remoção viaja por
  omissão, e o active_scaffold substitui a associação pelo conjunto submetido
  (não há `accepts_nested_attributes_for` para ela). Consequência para quem for
  medir validação: **por esta tela nada fica `marked_for_destruction?`**, então
  código guardado por essa condição não é exercitado daqui, e sonda montada sobre
  ela mede o caminho errado.
- **Confirme pela lista, nunca pela ausência de erro na tela** — ver o 500 abaixo,
  que grava o registro e mostra o painel de erro ao mesmo tempo.

## Ruído conhecido, que não é regressão

Estas rotas não respondem 200 na varredura, e não é defeito da aplicação:

- `406` em `/advisements/to_pdf`, `/enrollments/to_pdf`, `/scholarships/to_pdf`,
  `/scholarship_durations/to_pdf` e `/email_templates/builtin` — a lista chama a
  rota sem o formato que ela exige.
- `404` em `/cities/autocomplete`, `/countries/autocomplete`,
  `/states/autocomplete` e `/notifications/notify` — rotas que só existem com
  parâmetro.
- `500` (`CanCan::AccessDenied`) em `/pendencies`, **no papel Aluno**.

Aparecem nos dois lados da comparação e devem ser ignorados como achado — mas se
**mudarem** de status entre "antes" e "depois", aí é sinal.

**A lista é verificada na captura "antes" de cada rodada, e corrigida ali
mesmo.** Entrada que voltou a responder 200 sai desta lista no mesmo commit; ruído
que apareceu, entra. "Ruído conhecido" que envelhece manda ignorar um 500 que, se
voltar, é regressão de verdade — e essa é a única defesa contra isso.

### Duas rotas divergem sempre, porque a captura escreve nelas

`/reports` lista os documentos gerados e `/versions` é o log de auditoria. A
própria varredura alimenta os dois: baixar histórico e boletim assinados cria um
registro por chamada, e cada `--role` grava `actual_role` no usuário, que o log
audita. O lado "depois" ganha linhas que o "antes" não tem, e elas são da rodada,
não da mudança.

São diferença de **conteúdo**, não de status, então não entram na lista acima.
Antes de investigar qualquer uma, olhe a autoria e o horário das linhas novas: se
forem da conta de captura, no intervalo da rodada, são pegada do instrumento.

**Sonda que liga o aluno de teste a alguém faz a página desse alguém divergir.**
O cenário do `probe_orientador_credenciado.rb`, por exemplo, põe o aluno de teste
na tabela de orientandos de um professor real: a rota dele sai de "-" para uma
linha com o marcador, e isso aparece como a maior diferença de pixel da rodada.
Antes de investigar uma rota que divergiu sozinha, procure o marcador
`ZZ-TESTE-HOMOLOG` no diff do texto — achando, é pegada, não regressão.

### Duas telas trocam de estado entre capturas do mesmo código

- `/scholarships/:id` — o rótulo do ano na linha do tempo flutua até a borda
  esquerda por animação, e a foto pega ora antes, ora depois: a faixa dos meses
  difere em pixel, sem diferença de texto.
- `/notifications/:id` — o editor do corpo (CodeMirror) ora rende uma linha em
  branco antes da primeira, ora não: uma linha de texto a mais ou a menos.

Diferença só nessas faixas se confirma com o A/A do lado "depois": capture a
rota algumas vezes no mesmo deploy, cada vez numa pasta nova, e veja os dois
estados aparecerem.

### Não confunda template oculto com erro na tela

O active_scaffold deixa no DOM, **oculto**, um painel
`.error-message.message.server-error` com a mensagem genérica de erro.
Reconheça-o pela classe e pela visibilidade, nunca pelo texto: ele vem do
`pt-BR.yml` ou, sem a chave lá, do inglês da gem, e pode diferir entre as duas
versões que a sonda compara. Ler o `innerText` dele sem checar visibilidade faz
**qualquer** página parecer quebrada: um "salvar devolve 500" pode ser esse
painel invisível, com o registro gravando e o servidor respondendo 302.

Ao sondar erro por Selenium, leia o primeiro painel **visível** entre todos, com
as funções do `explore_common.rb`:

```ruby
erro = erro_visivel(driver)          # nil se nenhum painel visível

# outro seletor, ou o painel dentro de um script maior da sonda:
driver.execute_script(<<~JS)
  #{JS_PRIMEIRO_VISIVEL}
  var e = primeiroVisivel('#errorExplanation');
  return e ? e.innerText.trim() : null;
JS
```

`querySelector` traz o primeiro painel do DOM, visível ou não. Com o oculto na
frente, testar a visibilidade só dele devolve `nil` numa tela que recusou.

Cruze com a rede: sem resposta não-2xx no log de performance **e** sem 500 no
`log/production.log` do servidor, o erro está na sua sonda, não na aplicação.

**A recusa de gravação sai em `.errorExplanation`.** Nas telas do active_scaffold
o título é "Não foi possível gravar", no alto do formulário e de novo na linha do
subform que causou o erro; nas telas públicas da seleção, o título é outro. As do
Devise e a de inscrição em disciplinas usam `#error_explanation`, e o
`.error-message` visível é o erro genérico do pedido AJAX que falhou. O
`erro_visivel` procura os três e devolve o primeiro da página.

`nil` diz só que nenhum painel está à vista, não que salvou: confirme relendo o
registro, e tire screenshot, que desempata quando a leitura do DOM e o resultado
discordam.

## Regras de segurança

- **Somente leitura** durante as capturas. A escrita acontece nos passos 2, 4 e 6
  da ordem de execução, deliberada e sempre fora da janela entre as duas fotos.
- **Antes de disparar notificação**, rode o `simulate` e conte as mensagens.
  Notificação `individual` gera uma mensagem por linha do resultado — uma
  consulta ampla enche a caixa de quem recebe. As de prefixo `CORD` mandam um
  e-mail só.
- **Trate a homologação como se enviasse e-mail de verdade.** Ela roda em
  ambiente **production** (o repositório não tem `staging.rb`), com a entrega
  que a instalação configurou, e a cópia tem endereços reais. O que impede
  vazamento é **uma** variável de banco, `CustomVariable.redirect_email`
  (tela *Configurações → Variáveis*), e ela vale tanto para notificações
  (`lib/notifier.rb`) quanto para o Devise (`app/mailers/devise_mailer.rb`).
  Tabela verdade — **confira o valor vivo antes de qualquer disparo**:
  - `""` (vazio) = trava mestra, **nada envia** (default do seed).
  - **`nil`** (variável ausente) = **PERIGO: envia ao destinatário real**. Não
    dispare nada neste estado.
  - **um endereço** = envia e **redireciona tudo** para ele; assunto ganha
    "(Originalmente para <real>)". É o estado seguro e verificável.
- **Destravar para exercitar e-mail:** o `trava_email.rb` troca a variável no
  servidor, por `rails runner`, sem nunca apagá-la; `<endereço>` destrava
  redirecionando e `VAZIA` repõe a trava. Antes e depois, confira pela tela com
  o `conferir_redirect_email.rb destravada` e o `… travada`. Deixe destravada
  só enquanto o exercício roda, e fora do horário em que a instalação agenda a
  `maintenance:run`: ela dispara as notificações agendadas, e com a variável
  destravada elas saem todas para o endereço de teste. O envio grava uma linha
  em `notification_logs` por mensagem; apague as do exercício ao fim.
- **Sonda que leva o servidor a mandar o e-mail de exceção roda só quando
  a mudança toca o caminho que ela mede.** Esse e-mail sai pelo
  `exception_notification`, fora da trava `redirect_email`, e na cópia
  chega aos destinatários de verdade. Três caminhos o disparam: formulário
  de inscrição com erro que chega ao servidor (o `ApplyController` notifica
  cada recusa), POST com token de CSRF que não bate (o
  `notify_invalid_token`, que o `probe_erros_producao.rb` exercita) e busca
  que responde 500 (o `probe_campos_widgets.rb`, que pula os campos de
  defeito conhecido por `CAMPOS_PULADOS`). Fora
  disso, a sonda mede o que o usuário vê antes do servidor, o bloqueio no
  navegador, e a recusa no servidor fica com os request specs. A mudança
  que toca o caminho ganha sonda própria para o envio, com o roteiro dela
  dizendo quantos e-mails saem.
- **Mensagem que a tela só alcança pelo reCAPTCHA** (o `create` e o `find` da
  inscrição): exercite pela tela, com o reCAPTCHA
  desligado pelo tempo do exercício (ver "Exercício de e-mail da inscrição").
  Compor a mensagem no servidor, com `prepare_message` sobre uma candidatura
  não gravada, mede o modelo e a entrega, não o controller.
- **Ler o e-mail redirecionado:** se a sessão tem acesso à caixa do endereço de
  teste, leia as mensagens e os links por ele. Senão, **peça ao usuário para
  colar** as mensagens que chegaram — o link de token vem no corpo e basta para
  prosseguir.
- **Reset de senha da conta de captura:** ao completar um reset de teste,
  redefina para o **mesmo valor** do env (`SAPOS_STAGING_PASS`) — trocar quebra o
  login dos scripts de captura.
- **Não repita um POST cujo resultado foi ambíguo.** `execute_now` responde 302
  sem corpo tanto em sucesso quanto em falha; confirme pela tela de notificações
  enviadas, não pela "Próxima Execução", que ele não altera.
- **Dado pessoal não sai do disco local.** As capturas contêm nome, e-mail e nota
  de aluno. Não versione os diretórios de captura, não cole trechos em issue ou
  PR, e descreva achados genericamente. Ao inspecionar, extraia as colunas de que
  precisa em vez de despejar a página inteira.

## Diferença esperada em PDF

Todo PDF vai acusar diferença, e quase sempre é benigna. O `compare_binary.rb`
já imprime a bounding box ao lado da contagem; para investigar uma página
específica à mão, localize **onde** os pixels mudaram:

```bash
magick \( antes.png -background white -flatten \) \
       \( depois.png -background white -flatten \) \
  -compose difference -composite -colorspace Gray -threshold 0 -format "%@" info:
```

O `-background white -flatten` não é opcional: os PNGs são `PaletteAlpha`, e sem
achatar sobre o branco o composite de diferença devolve uma bbox vazia
(`0x0+...`) — parece "sem diferença" numa página que mudou.

- Uma faixa estreita no rodapé (poucas centenas de px), na mesma posição em
  todas as páginas, é a hora de geração. Benigno.
- Nos documentos com assinatura digital (histórico e boletim), a área do QR code
  muda por inteiro a cada geração, porque cada chamada cria um registro novo com
  identificador próprio. Benigno — e lembre que **essas rotas escrevem**.
- Diferença espalhada pela página, ou em faixa larga fora do rodapé, merece
  inspeção visual: recorte a região nos dois lados e olhe.

```bash
magick antes.png -crop 560x110+80+1035 +repage /tmp/antes.png
```

Contagem de pixels sozinha engana: `compare -metric AE` imprime notação
científica (`4.5e+07`) e diverge de uma contagem real em PNG paletizado — por
isso o `compare_binary.rb` mede pela média do composite achatado, não pelo AE.
**Quando a contagem e a imagem discordarem, olhe a imagem**: é o que distingue
"QR code novo por desenho" de "regressão de renderização".

## Rota que dá 500 é sinal, não ruído

A varredura aciona o notificador de exceções da aplicação, então erro 500 vira
e-mail. Isso é desejável: foi assim que apareceram bugs pré-existentes. Não
remova rotas da lista só para silenciar o alerta — corrija a aplicação.
