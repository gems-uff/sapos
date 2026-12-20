# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Carregado pelo mutant (config/mutant.yml, `requires`) antes de procurar os
# subjects. O mutant so enxerga a constante que ja esta carregada, e o Zeitwerk
# carrega sob demanda: sem o eager_load!, `Query*` nao casa com nada.
#
# A cobertura fica desligada: o simplecov mede o processo inteiro e cada
# mutante roda num processo filho, entao o relatorio sairia sem sentido e a
# rodada, mais lenta.
ENV["RAILS_ENV"] ||= "test"
ENV["SKIP_COVERAGE"] ||= "1"

require_relative "../../config/environment"
Rails.application.eager_load!
