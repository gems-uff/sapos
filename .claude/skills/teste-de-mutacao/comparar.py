#!/usr/bin/env python3
"""Compara, mutante a mutante, duas pastas de sessoes do mutant.

Uso: python3 -I comparar.py <referencia> <outra>

Todo mutante da referencia tem de existir na outra com o mesmo resultado; o que
so existe na outra e contado e ignorado. As pastas sao sessoes/ do lote.sh, e
para cada subject vale a sessao mais recente (os nomes de arquivo sao UUIDv7).

O mutante e reconhecido pelo metodo e pelo codigo alterado, nao pelo caminho do
arquivo: a comparacao vale entre maquinas.

Morte falsa so aparece em mutante que devia sobreviver: com poucos vivos na
referencia, a comparacao prova pouco.

Sai com 0 quando nada diverge; com 1 quando ha divergencia, quando o codigo
intacto falhou em alguma das duas (o mutante morre pelo motivo errado, e duas
rodadas erradas sao identicas) ou quando nao ha mutante para comparar.
"""
import gzip
import json
import os
import sys


def resultado(c):
    # Do processo, e nao do criterio: o mutante cujo processo caiu (falta de
    # memoria, por exemplo) nao tem resultado, e o mutant o conta como vivo.
    processo = c["mutation_result"]["isolation_result"]
    if processo["timeout"] is not None:
        return "timeout"
    if processo["value"] is None:
        return "caiu"
    return "morto" if c["criteria_result"]["test_result"] else "vivo"


def ler(pasta):
    subjects = {}
    for nome in sorted(f for f in os.listdir(pasta) if f.endswith(".json.gz")):
        with gzip.open(os.path.join(pasta, nome)) as arquivo:
            for s in json.load(arquivo).get("subject_results", []):
                subjects[s["expression_syntax"]] = s
    mutantes, controles_falhos = {}, []
    for metodo, s in subjects.items():
        for c in s["coverage_results"]:
            m, r = c["mutation_result"], resultado(c)
            if m["mutation_type"] != "evil":
                # No controle, test_result verdadeiro quer dizer que os specs passaram.
                if r != "morto":
                    controles_falhos.append((metodo, "falhou" if r == "vivo" else r))
                continue
            chave = (metodo, m["mutation_type"], m["mutation_source"])
            mutantes[chave] = (r, m["mutation_diff"] or "")
    return mutantes, controles_falhos


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    a, falhos_a = ler(sys.argv[1])
    b, falhos_b = ler(sys.argv[2])
    divergentes = [(k, a[k][0], b[k][0] if k in b else "ausente") for k in a if k not in b or a[k][0] != b[k][0]]

    vivos = sum(r == "vivo" for r, _ in a.values())
    print(f"comparados: {len(a)} ({vivos} vivos na referencia)  so na outra: {len(b.keys() - a.keys())}  "
          f"divergentes: {len(divergentes)}")
    for pasta, falhos in ((sys.argv[1], falhos_a), (sys.argv[2], falhos_b)):
        for metodo, motivo in falhos:
            print(f"controle {motivo}: {metodo} em {pasta}")
    for (metodo, _, _), antes, depois in sorted(divergentes):
        print(f"{metodo}\t{antes} -> {depois}")
    for chave, antes, depois in sorted(divergentes):
        print(f"\n### {chave[0]}: {antes} -> {depois}\n{a[chave][1]}")
    if not a:
        print(f"nenhum mutante em {sys.argv[1]}: veja os logs da rodada")
    sys.exit(1 if divergentes or falhos_a or falhos_b or not a else 0)


if __name__ == "__main__":
    main()
