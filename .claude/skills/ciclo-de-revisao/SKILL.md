---
name: ciclo-de-revisao
description: Conduz mudança difícil por rodadas de implementação e revisão independente contra um contrato escrito, com teto de rodadas. Use quando o mantenedor pedir um ciclo de revisão e correção, ou ao retomar um.
---

# Ciclo de revisão e correção

Para a mudança em que cada review acha uma exceção nova. A sessão orquestra:
desenha o contrato, despacha agentes e tria. Modelo forte no desenho, na
orquestração e na revisão; a implementação pode ir em modelo mais fraco.
Modelo e esforço de cada papel, o nível do `/code-review` e o teto de rodadas
são do mantenedor, combinados antes da primeira rodada.

## Dois arquivos, na pasta de trabalho da issue, fora do checkout

- **Contrato**: os casos numerados do comportamento esperado, o que fica
  fora e as regras de prova, sem opinião sobre o código. Implementador e
  revisor recebem o contrato e o diff.
- **Estado**: história, conclusões e próximo passo. Cada passo grava ali o
  que fez, com a seed de cada suíte, antes de o seguinte começar. O revisor
  trabalha sem ele.

O contrato fecha com o aval do mantenedor. Ambiguidade que uma rodada revela
se esclarece no contrato; caso que entra ou sai é decisão do mantenedor.

## A rodada

1. **Specs vermelhos.** Um agente escreve o spec de cada caso e o vê falhar.
   Pronto quando cada vermelho tem o motivo conferido e os controles passam.
2. **Implementação.** O mesmo agente. Pronto quando os specs do passo 1
   passam sem alteração.
3. **Releitura.** O orquestrador relê o diff contra o contrato, caso a caso,
   e roda a suíte inteira.
4. **Revisão independente.** Agente novo a cada rodada, no modelo combinado.
   É ele quem abre o `/code-review` sobre o diff: aberto pela sessão, o
   review herda o modelo dela. Com o contrato em mãos, ele ataca: escreve
   sondas (specs de prova), aplica mutantes e diz, de cada achado, se
   acontece também sem a mudança. A árvore é dele enquanto trabalha. Pronto
   quando entrega os itens e o código confere com o da entrada.
5. **Triagem.** O orquestrador dá destino a cada item e decide se há nova
   rodada.

## Triagem

| O revisor trouxe | Destino |
|---|---|
| Reproduzido, e viola o contrato ou é caso novo que o usuário enxerga | conta: nova rodada |
| Reproduzido, e acontece igual sem a mudança | rascunho de issue, com a sonda |
| Mutante vivo ou caso sem spec | spec antes do commit, sem gastar rodada |
| Só lido, sem disparo no sistema | relatório |

Sonda útil vira spec definitivo; as outras saem da árvore antes da suíte.

## Parada

- **Convergiu**: revisão sem item que conta e suíte verde. Relatório ao
  mantenedor: o que cada revisão achou e para onde foi.
- **Teto**: a última rodada ainda trouxe item que conta. Pare e leve as
  saídas ao mantenedor, com a recomendada. A primeira a pesar é o **ponto
  seguro**: o último estado que um revisor viu sem item que conta, com o
  caso teimoso fora do contrato e numa issue própria.

Correção que cria a exceção seguinte no mesmo canto é sinal de desenho:
antecipe a parada em vez de gastar o teto.
