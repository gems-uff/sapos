---
name: ciclo-de-revisao
description: Conduz mudança difícil por rodadas de implementação e revisão independente contra um contrato escrito, com teto de rodadas. Use quando o mantenedor pedir um ciclo de revisão e correção, ou ao retomar um.
---

# Ciclo de revisão e correção

Para a mudança em que cada revisão acha uma exceção nova. A sessão orquestra:
escreve o contrato, despacha agentes, tria e faz a revisão final.

## Papéis, modelo e esforço

Configuração base. O mantenedor a ajusta antes da primeira rodada, e o ajuste
vale só para aquele ciclo.

| Papel | Quem | Modelo | Esforço | Quando |
|---|---|---|---|---|
| Orquestrador | a sessão | Opus | `high` | o ciclo inteiro |
| Implementador | um agente por rodada, o mesmo no vermelho e no conserto | Sonnet | `medium` | rodada de conserto |
| Revisor | agente novo a cada rodada | Opus, nunca Fable | `high` | toda rodada |
| `/code-review` | aberto pelo revisor, num fork dele | o do revisor | nível `xhigh` na primeira revisão (o ramo inteiro), `high` nas seguintes (o delta) | toda revisão |
| Projetista | agente novo, só leitura | Fable, se a conta tem acesso e cota; senão Opus | `high` no Fable, `xhigh` no Opus | rodada de desenho |

- **Tudo explícito no prompt.** O agente sem esforço declarado herda o da
  sessão, e o `/code-review` sem nível repete o último nível digitado, mesmo
  de outra sessão. O orquestrador passa modelo e esforço a cada agente, e o
  prompt do revisor dá o nível do `/code-review`.
- **Revisor fora do Fable.** O `/code-review` herda o modelo de quem o abre,
  e em Fable o par revisor e `/code-review` custa várias vezes o de Opus sem
  achar mais.
- **`max` fora das rodadas.** Abre muitos revisores e traz achado incerto, que
  o revisor teria de provar um a um. Fica como passada opcional, a pedido do
  mantenedor, quando o ciclo converge numa correção de segurança, antes da
  revisão final do orquestrador.
- **Cota.** Se a instalação expõe o uso da conta, o orquestrador o lê antes de
  despachar revisor ou projetista; com a janela de 5 horas acima de 70% ou a
  de 7 dias acima de 85%, para e pergunta. A revisão que cai no limite no meio
  é paga duas vezes.
- O estado anota os tokens de cada agente: é com eles que esta tabela se
  recalibra.

## Dois arquivos, na pasta de trabalho da issue, fora do checkout

- **Contrato**: os casos numerados do comportamento esperado, o que fica fora
  e as regras de prova, sem opinião sobre o código. Caso com combinação de
  condições vira **tabela verdade**, uma linha por combinação; o spec é
  dirigido pela tabela, um exemplo por linha, com o número da linha na
  descrição. O contrato fecha com o aval do mantenedor; caso que entra ou sai
  é decisão dele.
- **Estado**: cada passo grava ali o que fez, com a seed de cada suíte, antes
  de o seguinte começar. Só o orquestrador o lê.

## A rodada

1. **Vermelho.** O implementador escreve o spec de cada caso (ou linha) e o vê
   falhar pelo motivo certo, com controle verde.
2. **Conserto.** O mesmo agente. Pronto quando os specs do passo 1 passam sem
   alteração.
3. **Commit.** O orquestrador lê o diff de código e commita, um commit por
   assunto. O delta da rodada é um intervalo de commits.
4. **Revisão.** Agente novo a cada rodada, numa pasta neutra, fora da pasta
   da issue, com o contrato colado no prompt: o `/code-review`, que ele mesmo
   abre sobre o intervalo, roda num fork dele e lê o que estiver ao lado. Ele
   vê os specs do implementador no diff e ataca com os dele: sondas, mutantes
   (skill `teste-de-mutacao`, nos métodos alterados) e, de cada achado, se
   acontece também sem a mudança.
5. **Triagem**, pela tabela abaixo.

Os specs da rodada rodam em MariaDB com a configuração do servidor (skill
`suite-mariadb`). Escolha de produto que surgir no caminho: o orquestrador
segue na saída que julga melhor, marca como reversível e a lista no fim.

## Triagem

Achado só segue vivo com caso de teste. Plausível sem prova é descartado, com
registro.

| Categoria | Critério | Destino | Nova rodada |
|---|---|---|---|
| Viola o contrato | caso de teste vermelho contra um caso | conserta | sim |
| Defeito fora do contrato | vermelho; nasce da mudança, ou é anterior, pequeno e relacionado | vira caso do contrato e conserta no ramo, em commit próprio | sim |
| Defeito anterior que pede desenho | grande ou sem relação | issue com a reprodução | não |
| Cobertura | mutante vivo, caso sem teste, teste que só cai num banco | teste novo ou consertado | não |
| Texto ou sobra | comentário, mensagem, documentação, código sem uso, cópia do mesmo trecho | corrige; cópia se unifica pela `safe-refactor` | não |
| Sem prova | plausível sem caso de teste, ou refutado | descarta, com registro | não |

- **Issue**: com dono só a que se ataca agora; a que espera nasce sem dono,
  para alguém pegá-la. Defeito que se conserta no ramo leva o prefixo da issue
  do ramo, e só ganha issue própria quando merece registro separado. Sem o
  mantenedor por perto, o ciclo não abre issue: lista no relatório o que
  mereceria uma.
- **Vulnerabilidade** tem registro privado, fora do repositório, em vez de
  issue. A que nasce da mudança é violação do contrato. A que já existia sai
  junto com o PR quando o assumimos (o push espera o lançamento poder vir logo
  depois, commit de descrição genérica), e sozinha quando o devolvemos (ramo
  da `main`, release em seguida).

## Desenho e teto

Dois contadores. **Por caso**: na primeira aparição, conserto comum; quando
volta, **rodada de desenho**: o projetista devolve a causa raiz, a tabela
verdade de todos os cenários, um critério único e um caso de teste por linha;
a tabela entra no contrato e a rodada seguinte o implementa. Volta depois do
desenho: o ciclo para, salvo quando é linha que faltou na tabela e o conserto
cabe no ponto único que o desenho criou (então entra a linha e segue).
**Global**: 6 rodadas, contando as de desenho.

## Parada

- **Convergiu**: triagem sem violação do contrato nem defeito novo. Entram os
  consertos de cobertura e texto, a revisão final do orquestrador (o diff
  inteiro contra o contrato), a suíte inteira em MariaDB e, enquanto o SQLite
  existir na suíte, uma rodada final nele. Relatório ao mantenedor: o que cada
  revisão achou e para onde foi, mais as escolhas reversíveis.
- **Parou sem convergir** (caso voltou depois do desenho, ou o teto global):
  leve as saídas ao mantenedor, com a recomendada. A primeira a pesar é o
  **ponto seguro**: o último estado que um revisor viu sem achado que pede
  rodada, com o caso teimoso fora do contrato e numa issue própria.
