# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "simplecov"

# Tira um trecho do exemplo do mapa de cobertura que o mutant lê (seção
# `contexts` do coverage/coverage.json, gravada com COVERAGE_TRACK_TESTS=1). A
# cobertura da suíte não muda: a linha executada na pausa continua contada, só
# não é atribuída ao exemplo.
#
# Serve à montagem cara que muitos exemplos repetem sem ser o que eles testam.
# O conjunto de dados das matrizes executa a criação de quase todo modelo; no
# mapa, cada método desses selecionaria todas as matrizes, e o mutante dele não
# caberia no tempo. O preço: o mutante que só a montagem quebraria aparece
# vivo, e se descarta na triagem rodando os specs do método.
#
# Depende de interno do simplecov: o TestTracker grava o trecho aberto
# (@segment) quando close_segment recebe a foto final, e o mapa soma os trechos
# do mesmo exemplo. A pausa fecha o trecho e abre outro, do mesmo exemplo, na
# saída. spec/config/suite_coverage_map_spec.rb acusa a versão que mudar isso.
module CoverageMapPause
  module Tracker
    def pause
      segment = @segment
      return yield unless segment

      close_segment(Coverage.peek_result)
      begin
        yield
      ensure
        @segment = segment.class.new(segment.id, Coverage.peek_result)
      end
    end
  end
  SimpleCov::TestTracker.include(Tracker)

  # Sem mapa a gravar, só roda o bloco.
  def self.pause(&)
    tracker = SimpleCov.test_tracker
    tracker ? tracker.pause(&) : yield
  end
end
