# Campanha de mutação

Uma campanha varre uma área do sistema atrás de lacunas de teste, defeitos e
código morto. Vale pela leitura dos sobreviventes, não pela execução: área
pequena lida até o fim rende mais que o sistema inteiro rodado e não lido.

Se a instalação mantém parâmetros locais para esta skill (o contexto da sessão
aponta onde), leia-os antes de começar: máquina, caminho do clone, número de
workers medido.

## 1. Escolher a área

```bash
mkdir -p tmp/mutant
python3 -I .claude/skills/teste-de-mutacao/mapa_de_bugs.py > tmp/mutant/bugs.tsv
```

Lista, por arquivo de `app/` e `lib/`, quantas issues de Bug fechadas tocaram
nele. Escolha com o mantenedor um punhado de constantes e grave uma expressão
por linha em `tmp/mutant/area.txt` (`Classe`, `Modulo*`; `#` comenta a linha).

## 2. Preparar a máquina

- **Um clone, não uma worktree.** O `.git` da worktree aponta para um caminho
  que o contêiner não enxerga, e o `--since` deixa de funcionar.
- **Máquina compartilhada:** consulte a agenda de uso antes de entrar e não
  comece se alguém mede tempo nela; marque o período da campanha.
- **Uma rodada por vez.** Duas rodadas simultâneas disputam CPU, levam as
  classes grandes ao teto de tempo e estragam as duas.
- Docker basta, inclusive sem root.

```bash
.claude/skills/teste-de-mutacao/ambiente.sh subir
```

Sobe o MariaDB da série de produção com o `config/mariadb/server.cnf` e os
dados em tmpfs, e o Ruby com o checkout em `/app`; cria um banco por worker. Os
comandos seguintes entram no contêiner pelo `dx.sh`. O contêiner não tem
navegador: feature spec não roda lá.

**Número de workers:** meça uma vez por máquina, com uma classe pequena e uma
grande e alguns valores de `--jobs`. Em classe pequena a subida do Rails
domina e o ganho satura cedo; em classe grande os workers rendem até perto do
número de núcleos.

## 3. Rodar

```bash
D=.claude/skills/teste-de-mutacao
N=24 $D/gravar_mapa.sh
$D/dx.sh "JOBS=12 $D/lote.sh tmp/mutant/area.txt context_map tmp/mutant/b"
$D/dx.sh "JOBS=12 $D/lote.sh tmp/mutant/area.txt expression tmp/mutant/a"
```

A rodada pela cobertura (`b`) é a que vale; a por expressão (`a`) serve de
conferência e cobre o subject em que a cobertura estoura o tempo. Cada pasta
recebe os logs, o `resumo.tsv` (com `FIM` quando o lote termina) e a cópia das
sessões. Acompanhe pelo `resumo.tsv`: `saida` 124 é rodada que bateu no `TETO`.

## 4. Classificar e triar

```bash
python3 -I $D/classificar.py tmp/mutant/b/sessoes tmp/mutant/b.tsv
```

Confira primeiro `b_controle_falho.txt`: subject cujo código intacto já falha
não tem resultado válido, e precisa de rodada à parte. Depois leia, um por um,
os diffs de `b_semanticos.txt` e dê a cada um o destino da seção "Resolver cada
semântico confirmado" do `SKILL.md`. Spec novo é medido pelo mutant no próprio
método, antes e depois:

```bash
$D/dx.sh "bundle exec mutant run --jobs 1 'Classe#metodo'"
```

## 5. Fechar

**Pronto quando** cada sobrevivente semântico da área tem destino — spec,
issue ou justificativa — ou está listado como não triado no relatório.

- O relatório vai para o mantenedor: área, números por constante, o que cada
  spec novo matou, defeitos e código morto com o destino de cada um, o que
  ficou sem triar. Cada achado também vai, sozinho, para a issue a que
  pertence.
- Os specs vão num ramo, com a suíte inteira verde fora do contêiner (os
  feature specs precisam de navegador).
- `ambiente.sh descer`, e o período marcado na agenda é encerrado.
- Armadilha nova que mudaria o procedimento entra aqui ou no `SKILL.md`; o
  número da noite fica no relatório.
