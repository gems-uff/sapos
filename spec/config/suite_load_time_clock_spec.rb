# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require "prism"

# Data lida no carregamento dos specs envelhece: a rodada que atravessa a
# meia-noite compara a data de ontem com a de hoje, e o mutant carrega os specs
# uma vez e roda os mutantes horas depois. A leitura do relogio fica dentro de
# it, let, before, metodo ou, na factory, do bloco do atributo.
RSpec.describe "Leitura do relogio no carregamento dos specs" do
  # Acha a chamada que le o relogio fora de qualquer codigo que rode depois. O
  # bloco de nome desconhecido conta como executado no carregamento (o each que
  # gera exemplos e assim): um ajudante novo que adie o bloco entra em ADIADOS.
  leitor = Class.new(Prism::Visitor) do
    const_set(:RELOGIO, %i[today now current yesterday tomorrow ago from_now].freeze)
    const_set(:ADIADOS, %i[
      it its specify example scenario fit xit let let! subject subject! given given! background
      before after around prepend_before append_before prepend_after append_after
      lambda proc define_method
    ].freeze)
    const_set(:ESTRUTURA_DE_FACTORY, %i[define factory trait transient].freeze)

    attr_reader :linhas

    def initialize(factory:)
      @factory = factory
      @adiado = false
      @linhas = []
      super()
    end

    def visit_def_node(node) = adiando { super }
    def visit_lambda_node(node) = adiando { super }

    def visit_call_node(node)
      @linhas << node.location.start_line if !@adiado && self.class::RELOGIO.include?(node.name)
      return super unless node.block.is_a?(Prism::BlockNode) && adia?(node.name)

      visit(node.receiver)
      visit(node.arguments)
      adiando { visit(node.block) }
    end

    private
      def adia?(nome)
        @factory ? !self.class::ESTRUTURA_DE_FACTORY.include?(nome) : self.class::ADIADOS.include?(nome)
      end

      def adiando
        antes, @adiado = @adiado, true
        yield
      ensure
        @adiado = antes
      end
  end

  define_method(:linhas) do |codigo, factory: false|
    leitor.new(factory: factory).tap { |visitante| Prism.parse(codigo).value.accept(visitante) }.linhas
  end

  it "nenhum spec, factory ou suporte le o relogio no carregamento" do
    achados = Dir[Rails.root.join("spec/**/*.rb")].sort.flat_map do |arquivo|
      relativo = Pathname.new(arquivo).relative_path_from(Rails.root).to_s
      linhas(File.read(arquivo), factory: relativo.start_with?("spec/factories/")).map { |linha| "#{relativo}:#{linha}" }
    end

    expect(achados).to be_empty, "Relogio lido no carregamento:\n  #{achados.join("\n  ")}"
  end

  it "acusa a leitura no corpo do describe, na constante, no each e no argumento do exemplo" do
    expect(linhas(<<~RUBY)).to eq([1, 3, 4, 5])
      HOJE = Date.today
      describe "x" do
        ontem = 1.day.ago
        [Date.current].each { |dia| it("a") { dia } }
        it("b", quando: Time.zone.now) { }
      end
    RUBY
  end

  it "aceita a leitura no exemplo, no let, no before, no metodo e no lambda" do
    expect(linhas(<<~RUBY)).to be_empty
      describe "x" do
        let(:hoje) { Date.today }
        before(:each) { @agora = Time.current }
        def ontem = 1.day.ago
        [-> { Date.current }].each { |dia| it("a") { dia.call + Date.current } }
      end
    RUBY
  end

  it "na factory, aceita o bloco do atributo e acusa o valor solto" do
    expect(linhas(<<~RUBY, factory: true)).to eq([4])
      FactoryBot.define do
        factory :matricula do
          admissao { 2.years.ago }
          association :aluno, nascimento: 20.years.ago
        end
      end
    RUBY
  end
end
