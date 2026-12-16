#!/usr/bin/env python3
"""Onde os defeitos se concentram: arquivo e constante tocados pelos commits
das issues de Bug fechadas.

Le as issues fechadas com o campo Type igual a Bug (gh), acha os commits de
cada uma pelo prefixo do assunto ("Issue #N: ", do AGENTS.md, ou "#N", dos
commits mais antigos) e conta, por arquivo de app/ e lib/ que o mutant
alcanca, em quantas issues ele foi tocado. Arquivo que nao existe mais na
arvore atual fica de fora.

Uso, de dentro do checkout: python3 -I <este arquivo> [--limite 300] [--desde AAAA-MM-DD]
Saida (stdout, TSV ordenado): issues, arquivo, constante, numeros das issues.
"""
import json
import os
import subprocess
import sys
from collections import defaultdict

PASTAS = ("app/models/", "app/helpers/", "app/drops/", "app/mailers/", "app/uploaders/", "lib/")


def constante(caminho):
    for pasta in PASTAS:
        if caminho.startswith(pasta):
            rel = caminho[len(pasta):-len(".rb")]
            if rel.startswith("concerns/"):
                rel = rel[len("concerns/"):]
            return "::".join("".join(p.capitalize() for p in parte.split("_")) for parte in rel.split("/"))
    return None


def main():
    args = sys.argv[1:]
    limite = args[args.index("--limite") + 1] if "--limite" in args else "300"
    busca = "type:Bug"
    if "--desde" in args:
        busca += " closed:>=" + args[args.index("--desde") + 1]
    issues = json.loads(subprocess.check_output(
        ["gh", "issue", "list", "--state", "closed", "--search", busca, "--limit", limite, "--json", "number"]))
    por_arquivo = defaultdict(set)
    for issue in issues:
        n = issue["number"]
        saida = subprocess.check_output(
            ["git", "log", "--all", "--no-merges", "-E", "--format=", "--name-only",
             f"--grep=^(Issue )?#{n}([^0-9]|$)"], text=True)
        for caminho in set(saida.split()):
            if caminho.endswith(".rb") and constante(caminho) and os.path.exists(caminho):
                por_arquivo[caminho].add(n)
    linhas = sorted(por_arquivo.items(), key=lambda kv: (-len(kv[1]), kv[0]))
    print(f"# {len(issues)} issues de Bug fechadas lidas", file=sys.stderr)
    for caminho, ns in linhas:
        print(f"{len(ns)}\t{caminho}\t{constante(caminho)}\t{' '.join('#' + str(x) for x in sorted(ns))}")


if __name__ == "__main__":
    main()
