# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require "open3"

# A montagem do conjunto de dados fica fora do mapa de cobertura
# (spec/support/coverage_map_pause.rb). A linha que o corpo do exemplo também
# executa tem de continuar no mapa: sem ela, o mutant deixaria de rodar um spec
# que cobre o método. Roda noutro processo porque a contagem de linhas do Ruby
# é uma por processo, e a suíte pode estar usando a dela.
RSpec.describe "Pausa do mapa de cobertura" do
  let(:metodos) { %w[antes montagem corpo ambos] }
  # Um método a cada três linhas: o corpo do primeiro está na linha 2.
  let(:medido) { metodos.map { |nome| "def #{nome}\n  Integer(1)\nend\n" }.join }

  def exemplos_por_metodo(roteiro)
    Dir.mktmpdir do |pasta|
      pasta = File.realpath(pasta)
      arquivo = File.join(pasta, "medido.rb")
      File.write(arquivo, medido)
      programa = <<~RUBY
        require "json"
        require "simplecov"
        require #{Rails.root.join("spec/support/coverage_map_pause.rb").to_s.inspect}
        Coverage.start(lines: true)
        load #{arquivo.inspect}
        tracker = SimpleCov::TestTracker.new(root_regex: /\\A\#{Regexp.escape(#{pasta.inspect})}/)
        SimpleCov.instance_variable_set(:@test_tracker, tracker)
        #{roteiro}
        SimpleCov.instance_variable_set(:@test_tracker, nil)
        mapa = tracker.recorded_map
        puts #{metodos.inspect}.each_with_index.to_h { |m, i| [m, mapa.covering(#{arquivo.inspect}, 3 * i + 2)] }.to_json
      RUBY
      saida, status = Open3.capture2e(RbConfig.ruby, "-e", programa, chdir: pasta)
      expect(status).to be_success, saida
      JSON.parse(saida.lines.last)
    end
  end

  it "tira do exemplo a linha que só a montagem executou, e mantém as do corpo" do
    mapa = exemplos_por_metodo(<<~RUBY)
      SimpleCov.track_test("a:1") do
        antes
        CoverageMapPause.pause { montagem; ambos }
        corpo
        ambos
      end
    RUBY

    expect(mapa).to eq("antes" => ["a:1"], "montagem" => [], "corpo" => ["a:1"], "ambos" => ["a:1"])
  end

  it "não muda o mapa do exemplo seguinte" do
    mapa = exemplos_por_metodo(<<~RUBY)
      SimpleCov.track_test("a:1") { CoverageMapPause.pause { montagem }; corpo }
      SimpleCov.track_test("b:2") { montagem }
    RUBY

    expect(mapa).to eq("antes" => [], "montagem" => ["b:2"], "corpo" => ["a:1"], "ambos" => [])
  end

  it "retoma a gravação quando a montagem levanta exceção" do
    mapa = exemplos_por_metodo(<<~RUBY)
      SimpleCov.track_test("a:1") do
        begin
          CoverageMapPause.pause { montagem; raise "falhou" }
        rescue RuntimeError
          corpo
        end
      end
    RUBY

    expect(mapa).to eq("antes" => [], "montagem" => [], "corpo" => ["a:1"], "ambos" => [])
  end

  it "devolve o valor do bloco, com o mapa ligado ou desligado" do
    expect(CoverageMapPause.pause { :valor }).to eq(:valor)

    exemplos_por_metodo(<<~RUBY)
      SimpleCov.track_test("a:1") { CoverageMapPause.pause { :valor } == :valor or raise "perdeu o valor" }
    RUBY
  end

  it "vale para a montagem do conjunto de dados das matrizes" do
    dono = Class.new { include AbilityDataset }.new
    expect(CoverageMapPause).to receive(:pause)

    dono.build_ability_dataset
  end
end
