#!/usr/bin/env python3
"""Classifica os mutantes vivos das sessoes do mutant.

Para cada subject vale a sessao mais recente (os nomes de arquivo sao UUIDv7,
ordenados no tempo).

Categorias do mutante vivo:
  equivalente    o diff so tira um `self.` (ou troca `X.` pela propria classe
                 por `self.`): mesmo comportamento, questao de estilo.
  idiomatico     o diff troca por uma forma mais estrita do mesmo codigo
                 (send -> public_send, match -> match?, h[k] -> h.fetch(k)...):
                 sugestao de refatoracao, nao lacuna de teste.
  nao_exercitado o subject tem vivo o mutante que troca o corpo por `raise`:
                 nenhum teste selecionado chama o metodo.
  semantico      o resto: mudanca de comportamento que nenhum teste percebe.

Uso: python3 -I classificar.py <pasta de sessoes> <saida.tsv> [--desde UUID] [--ate UUID]

A pasta e a .mutant/results ou a sessoes/ que o lote.sh copia. Ao lado da
saida ficam <saida>_semanticos.txt (os diffs a ler), _controle_falho.txt
(subject cujo codigo intacto ja falha: o resultado dele nao vale),
_controle_lento.txt (controle que estourou o tempo: os mortos valem, parte
dos vivos e timeout) e _caidos.txt (mutante cujo processo caiu, em geral por
falta de memoria: o mutant o conta como vivo, mas ele nao tem resultado e pede
nova rodada).
"""
import gzip
import json
import os
import re
import sys


def linhas_do_diff(diff):
    menos = [l[1:] for l in diff.splitlines() if l.startswith("-") and not l.startswith("---")]
    mais = [l[1:] for l in diff.splitlines() if l.startswith("+") and not l.startswith("+++")]
    return menos, mais


SELF = re.compile(r"\bself\.(?=[a-z_])")


def equivalente(diff, subject):
    menos, mais = linhas_do_diff(diff)
    if not menos or len(menos) != len(mais):
        return False
    classe = subject.split("#")[0].split(".")[0].split("::")[-1]
    for a, b in zip(menos, mais):
        if a == b:
            continue
        if SELF.sub("", a) == SELF.sub("", b):
            continue
        # DateUtils.metodo -> self.metodo dentro de metodo de classe
        if a.replace(classe + ".", "self.") == b or b.replace(classe + ".", "self.") == a:
            continue
        return False
    return True


# Trocas que o mutant propoe como forma mais estrita do mesmo codigo. O
# sobrevivente diz que nenhum teste distingue as duas formas -- sugestao de
# refatoracao, nao lacuna de teste.
def idiomatico(diff):
    menos, mais = linhas_do_diff(diff)
    if not menos or len(menos) != len(mais):
        return False
    for a, b in zip(menos, mais):
        if a == b:
            continue
        ok = False
        if re.sub(r"\.send\(:(\w+)\)", r".\1", a) == b:
            ok = True
        for x, y in [(".send(", ".public_send("), (".send(", ".__send__("), (".match(", ".match?("),
                     (".to_s", ".to_str"), (".to_i", ".to_int"), (".to_a", ".to_ary")]:
            if a.replace(x, y) == b:
                ok = True
        # h[k] -> h.fetch(k)
        if re.sub(r"(\w)\[([^\[\]]+)\]", r"\1.fetch(\2)", a) == b:
            ok = True
        # a == b -> a.eql?(b) ; a != b -> !a.eql?(b)
        if re.sub(r"(\S+) == (\S+)", r"\1.eql?(\2)", a) == b or re.sub(r"(\S+) != (\S+)", r"!\1.eql?(\2)", a) == b:
            ok = True
        if re.sub(r"(\w+)\.to_i\b", r"Integer(\1)", a) == b:
            ok = True
        if not ok:
            return False
    return True


def corpo_raise(diff):
    # O corpo inteiro trocado por `raise`: entre o `def` e o `end` nao sobra
    # linha de contexto, so as removidas. Trocar um trecho (o corpo de um
    # bloco, um ramo) por `raise` nao diz que o metodo nao roda.
    linhas = [l for l in diff.splitlines() if not l.startswith("@@")]
    corpo = linhas[1:-1]  # sem a linha do def e a do end
    mais = [l[1:].strip() for l in corpo if l.startswith("+")]
    contexto = [l for l in corpo if l.startswith(" ")]
    return mais == ["raise"] and not contexto


def main():
    pasta, saida = sys.argv[1], sys.argv[2]
    desde = None
    ate = None
    args = sys.argv[3:]
    if "--desde" in args:
        desde = args[args.index("--desde") + 1]
    if "--ate" in args:
        ate = args[args.index("--ate") + 1]
    arquivos = sorted(f for f in os.listdir(pasta) if f.endswith(".json.gz"))
    if desde:
        arquivos = [f for f in arquivos if f >= desde]
    if ate:
        arquivos = [f for f in arquivos if f < ate]
    subjects = {}
    for f in arquivos:
        with gzip.open(os.path.join(pasta, f)) as g:
            d = json.load(g)
        for s in d.get("subject_results", []):
            subjects[s["expression_syntax"]] = (s, f)

    with open(saida, "w") as out:
        out.write("subject\tarquivo\tmutacoes\tvivos\tequivalentes\tidiomaticos\tnao_exercitado\tsemanticos\ttestes\n")
        detalhes = []
        controles_falhos = []
        controles_lentos = []
        caidos = []
        for nome, (s, f) in sorted(subjects.items()):
            vivos = []
            controle_falho = False
            for c in s["coverage_results"]:
                cr = c["criteria_result"]
                m = c["mutation_result"]
                if m["mutation_type"] == "neutral":
                    # o codigo original: tem de passar, senao o subject nao vale
                    # timeout do controle nao invalida os mortos (cada um teve
                    # spec falhando); so subconta os vivos
                    if not cr["test_result"] and not cr["timeout"]:
                        controle_falho = True
                    elif cr["timeout"]:
                        controles_lentos.append(nome)
                    continue
                if cr["test_result"] or cr["timeout"] or cr["process_abort"]:
                    continue
                if m["isolation_result"]["value"] is None:
                    caidos.append(f"### {nome}\n{m['mutation_diff']}")
                    continue
                vivos.append(m["mutation_diff"])
            if controle_falho:
                controles_falhos.append(nome)
            if not vivos:
                out.write(f"{nome}\t{s['source_path']}\t{s['amount_mutations']}\t0\t0\t0\t0\t0\t{len(s['tests'])}\n")
                continue
            nao_exerc = any(corpo_raise(v) for v in vivos)
            eq = [v for v in vivos if equivalente(v, nome)]
            idi = [v for v in vivos if v not in eq and idiomatico(v)]
            resto = [v for v in vivos if v not in eq and v not in idi]
            ne = len(resto) if nao_exerc else 0
            sem = 0 if nao_exerc else len(resto)
            out.write(f"{nome}\t{s['source_path']}\t{s['amount_mutations']}\t{len(vivos)}\t{len(eq)}\t{len(idi)}\t{ne}\t{sem}\t{len(s['tests'])}\n")
            if not nao_exerc:
                for v in resto:
                    detalhes.append((nome, v))
        with open(saida.replace(".tsv", "_controle_falho.txt"), "w") as cf:
            cf.write("\n".join(controles_falhos) + "\n")
        with open(saida.replace(".tsv", "_controle_lento.txt"), "w") as cf:
            cf.write("\n".join(controles_lentos) + "\n")
        with open(saida.replace(".tsv", "_caidos.txt"), "w") as cf:
            cf.write("\n".join(caidos))
    with open(saida.replace(".tsv", "_semanticos.txt"), "w") as out:
        for nome, v in detalhes:
            out.write(f"### {nome}\n{v}\n")


if __name__ == "__main__":
    main()
