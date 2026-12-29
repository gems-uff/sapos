# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# As consultas do seed que perguntam quem estava ativo numa data
# (seeds_unallocated_scholarships_spec.rb cobre a das bolsas não alocadas).
#
# A matrícula conta como ativa até o último dia do mês do desligamento e como
# desligada a partir do dia 1 do mês seguinte. As consultas comparam com
# "date < :data_consulta", que dá esse resultado porque o desligamento é gravado
# no último dia do mês.
#
# A suíte não carrega os seeds. O spec lê a consulta no arquivo, grava-a como o
# seed grava e a executa por Query#execute.
RSpec.describe "Consultas do seed que leem a data do desligamento" do
  include_context "consulta somente-leitura na conexao do teste"

  def gravar_consulta_do_seed(nome)
    seed = Rails.root.join("db/seeds/02.reports_notifications.rb").read
    item = seed[/^( +)(\{ name: "#{Regexp.escape(nome)}",\n.*?^\1\}),$/m, 2]
    raise "a consulta não está mais no seed com este nome: #{nome}" if item.nil?
    dados = eval(item) # rubocop:disable Security/Eval
    consulta = Query.new(dados.except(:params, :notifications))
    dados[:params].each { |param| consulta.params.build(param) }
    consulta.save!
    consulta
  end

  def linhas(consulta, parametros)
    resultado = consulta.execute(parametros)
    resultado[:rows].map { |linha| resultado[:columns].zip(linha.map { |valor| valor&.to_s }).to_h }
  end

  before(:each) do
    @nivel = FactoryBot.create(:level, name: "Mestrado")
    @regular = FactoryBot.create(:enrollment_status, name: "Regular")
    @matricula = matricular("Aluna Desligada")
    FactoryBot.create(:dismissal, enrollment: @matricula, date: Date.new(2026, 4, 1),
      dismissal_reason: FactoryBot.create(:dismissal_reason, name: "Titulação", description: "Titulado"))
  end

  def matricular(nome)
    FactoryBot.create(:enrollment, level: @nivel, enrollment_status: @regular, enrollment_number: "M-#{nome}",
      student: FactoryBot.create(:student, name: nome, sex: "F"), admission_date: Date.new(2024, 3, 1))
  end

  describe "as que perguntam quem estava ativo numa data" do
    [
      "Número de alunos ativos",
      "Número de alunos por nível e sexo",
      "Número de alunos ativos por nível e sexo",
    ].each do |nome|
      describe nome do
        before(:each) { @consulta = gravar_consulta_do_seed(nome) }

        def ativos_em(data)
          linhas(@consulta, data_consulta: data.to_s).sum { |linha| linha["num_alunos"].to_i }
        end

        it "conta a matrícula no mês anterior ao do desligamento (controle)" do
          expect(ativos_em(Date.new(2026, 3, 31))).to eq(1)
        end

        it "conta a matrícula do dia 1 ao último dia do mês do desligamento" do
          contagens = [1, 2, 15, 30].map { |dia| ativos_em(Date.new(2026, 4, dia)) }
          expect(contagens).to eq([1, 1, 1, 1])
        end

        it "não conta a matrícula a partir do dia 1 do mês seguinte (controle)" do
          expect(ativos_em(Date.new(2026, 5, 1))).to eq(0)
          expect(ativos_em(Date.new(2027, 1, 1))).to eq(0)
        end
      end
    end

    describe "ALUNOS ativos regulares para envio de boletim anexado" do
      before(:each) { @consulta = gravar_consulta_do_seed("ALUNOS ativos regulares para envio de boletim anexado") }

      def ativos_em(data)
        linhas(@consulta, data_consulta: data.to_s).pluck("name")
      end

      it "lista a matrícula até o último dia do mês do desligamento" do
        listas = [1, 2, 15, 30].map { |dia| ativos_em(Date.new(2026, 4, dia)) }
        expect(listas).to eq([["Aluna Desligada"]] * 4)
      end

      it "não lista a matrícula a partir do dia 1 do mês seguinte (controle)" do
        expect(ativos_em(Date.new(2026, 5, 1))).to eq([])
      end
    end
  end
end
