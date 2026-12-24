# Campanha de mutação

Uma campanha varre uma área do sistema atrás de lacunas de teste, defeitos e
código morto. Vale pela leitura dos sobreviventes, não pela execução: área
pequena lida até o fim rende mais que o sistema inteiro rodado e não lido.

O resultado de um mutante só vale se depende só dele. Com muitos processos em
paralelo, por horas, o estado dividido entre eles vira **morte falsa** (o spec
falha por causa de outro mutante, da rede ou do relógio) ou sobrevivência falsa.
Os passos 2, 3, 5 e 6 existem para isso, e a triagem só começa com a prova aprovada.

Roda em qualquer máquina com Docker, do computador do desenvolvedor a um
servidor. Se a instalação mantém parâmetros locais para esta skill (o contexto da
sessão aponta onde), leia-os antes de começar: máquina, acesso, caminho do clone,
número de workers medido.

## 1. Escolher a área

```bash
mkdir -p tmp/mutant
python3 -I .claude/skills/teste-de-mutacao/mapa_de_bugs.py > tmp/mutant/bugs.tsv
```

Lista, por arquivo de `app/` e `lib/`, quantas issues de Bug fechadas tocaram
nele. Escolha com o mantenedor um punhado de constantes e grave uma expressão
por linha em `tmp/mutant/area.txt` (`Classe`, `Modulo*`; `#` comenta a linha).

**Pronto quando** o mantenedor aprovou o `area.txt`.

## 2. Conferir a suíte hermética

A suíte fecha as portas por onde um mutante alcançaria outro. Cada barreira tem
o seu spec:

| Barreira | Onde | Spec em `spec/config/` |
|---|---|---|
| cache dos uploaders em pasta temporária | `spec/support/upload_root.rb` | `suite_upload_root_spec.rb` |
| arquivo novo no checkout é acusado | `spec/support/clean_checkout.rb` | `suite_clean_checkout_spec.rb` |
| conexão TCP não sai da máquina | `spec/support/no_network.rb` | `suite_no_network_spec.rb` |
| relógio lido só na hora do exemplo | — | `suite_load_time_clock_spec.rb` |

A pasta corrente fica no `Rails.root`, como em produção: trocá-la mataria o
mutante que tira o `Rails.root` de um caminho, que lá é equivalente.

Código novo que grava arquivo, abre conexão ou chama outro programa pede barreira
própria aqui e método no `ensaio.txt`.

**Pronto quando** `bundle exec rspec spec/config` está verde no commit da
campanha.

## 3. Isolamento por mutante

O mutant roda cada mutante num processo, inclusive os ganchos de suíte
(`before(:suite)`, `after(:suite)`): gancho que confere estado dividido entre
processos mata mutante à toa. O `spec/mutant/hooks.rb` dá um banco a cada worker
e, a cada mutante, uma pasta para o `Dir.tmpdir` e o cache dos uploaders. As
pastas ficam sob uma raiz só, que o `lote.sh` apaga no fim.

O `lote.sh` lista em `sobras.txt` o arquivo criado fora dessa raiz. Sobra é
defeito a investigar: ou falta barreira, ou o hook não alcança aquele caminho.

## 4. Preparar a máquina

- **Um clone, não uma worktree.** O `.git` da worktree aponta para um caminho
  que o contêiner não enxerga, e o `--since` deixa de funcionar.
- **Uma rodada por vez na máquina.** Duas disputam CPU e memória, levam as
  classes grandes ao teto de tempo e estragam as duas. No mesmo clone, a trava do
  `lote.sh` recusa a segunda.
- Docker basta, inclusive sem root.

```bash
.claude/skills/teste-de-mutacao/ambiente.sh subir
```

Sobe o MariaDB da série de produção com o `config/mariadb/server.cnf` e os
dados em tmpfs, e o Ruby com o checkout em `/app`; cria um banco por worker. Os
outros scripts entram no contêiner pelo `dx.sh`. O contêiner não tem navegador:
feature spec não roda lá.

**Número de workers:** o padrão sai do número de CPUs (`N`, do mapa, igual a ele;
`JOBS`, do mutant, a metade, no mínimo 2). A memória também limita: conte 1 GB por
worker, mais 1 GB para o banco, e baixe `N` e `JOBS` se o Docker tiver menos. O
`gravar_mapa.sh` falha quando um worker morre, porque o mapa sem os exemplos dele
daria sobrevivente falso. Para uma campanha longa, meça uma vez por máquina,
com uma classe pequena e uma grande e alguns valores de `JOBS`. Em classe pequena
a subida do Rails domina e o ganho satura cedo; em classe grande os workers
rendem até perto do número de núcleos. Numa máquina dividida, `CPUS` e `MEMORIA`
limitam o contêiner.

**Pronto quando** a última linha do `subir` mostra `tabelas_min` igual a
`tabelas_max`.

## 5. Rodar

```bash
D=.claude/skills/teste-de-mutacao
$D/rodada.sh tmp/mutant/r1
```

Encadeia o ensaio, o mapa de cobertura, a área e a prova; as fases estão no
cabeçalho do script. O **ensaio** roda os métodos do `ensaio.txt`, os que tocam
arquivo, relógio ou conexão própria, um mutante por vez e depois em paralelo. Se
os dois discordam, o script para: a rodada herdaria o defeito. O mutante que
estoura o tempo ou cujo processo cai conta como divergência ou controle falho,
não como resultado. Morte falsa só aparece em mutante que devia sobreviver: o
`comparar.py` diz quantos vivos há na referência, e poucos provam pouco.

A fase `b`, pela cobertura, é a que vale; a `a`, por expressão, serve de
conferência e cobre o subject em que a cobertura estoura o tempo. Acompanhe pelo
`fases.tsv` e pelo `resumo.tsv` de cada fase (`FIM` quando ela termina): `saida`
124 é rodada que bateu no `TETO`.

## 6. Provar

O `rodada.sh` termina com a prova, em `prova.txt`:

- **estabilidade:** o ensaio repetido depois da área dá, mutante a mutante, o
  resultado do ensaio isolado;
- **sem vazamento:** nenhum `sobras.txt` tem linha.

Havendo rodada anterior do mesmo commit, compare também com ela, e explique cada
diferença:

```bash
python3 -I $D/comparar.py <rodada anterior>/b/sessoes tmp/mutant/r1/b/sessoes
```

Entre SQLite e MariaDB, a diferença esperada é a de acento e caixa em consulta e
unicidade. Divergência sem explicação vira reprodução: o mutante sozinho, duas
vezes, com `--jobs 1`. Estado dividido é o que aparece quando o isolado e o
paralelo discordam.

**Pronto quando** a última linha do `rodada.sh` é `prova: passou` e toda
diferença com a rodada anterior tem explicação.

## 7. Classificar e triar

```bash
python3 -I $D/classificar.py tmp/mutant/r1/b/sessoes tmp/mutant/r1/b.tsv
```

Confira primeiro `b_controle_falho.txt`: subject cujo código intacto já falha
não tem resultado válido, e precisa de rodada à parte. O mesmo vale para o
mutante de `b_caidos.txt`, cujo processo morreu, em geral por falta de memória:
o mutant o conta como vivo. Depois leia, um por um,
os diffs de `b_semanticos.txt` e dê a cada um o destino da seção "Resolver cada
semântico confirmado" do `SKILL.md`. Spec novo é medido pelo mutant no próprio
método, antes e depois:

```bash
$D/dx.sh "bundle exec mutant run --jobs 1 'Classe#metodo'"
```

## 8. Fechar

**Pronto quando** cada sobrevivente semântico da área tem destino — spec,
issue ou justificativa — ou está listado como não triado no relatório.

- O relatório vai para o mantenedor: commit, área, a prova, números por
  constante, o que cada spec novo matou, defeitos e código morto com o destino de
  cada um, o que ficou sem triar. Cada achado também vai, sozinho, para a issue a
  que pertence.
- Os specs vão num ramo, com a suíte inteira verde fora do contêiner (os
  feature specs precisam de navegador).
- `ambiente.sh descer`.
- Armadilha nova que mudaria o procedimento entra aqui ou no `SKILL.md`; o
  número da rodada fica no relatório.
