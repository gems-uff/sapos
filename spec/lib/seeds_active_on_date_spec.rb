# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# As consultas do seed que leem a data da admissão ou a do desligamento contra uma
# data ou um ano (seeds_unallocated_scholarships_spec.rb cobre a das bolsas não
# alocadas).
#
# A matrícula conta como ativa do dia 1 do mês da admissão ao último dia do mês do
# desligamento. As consultas comparam com "admission_date <= :data_consulta" e
# "date < :data_consulta", que dão esse resultado porque a admissão é gravada no
# dia 1 e o desligamento, no último dia do mês.
#
# A suíte não carrega os seeds. O spec lê a consulta no arquivo, grava-a como o
# seed grava e a executa por Query#execute.
RSpec.describe "Consultas do seed que leem a data da admissão ou a do desligamento" do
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

        it "não conta a matrícula até o último dia do mês anterior ao da admissão (controle)" do
          expect(ativos_em(Date.new(2024, 2, 1))).to eq(0)
          expect(ativos_em(Date.new(2024, 2, 29))).to eq(0)
        end

        it "conta a matrícula a partir do dia 1 do mês da admissão" do
          contagens = [1, 2, 15, 31].map { |dia| ativos_em(Date.new(2024, 3, dia)) }
          expect(contagens).to eq([1, 1, 1, 1])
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

    [
      "ALUNOS ativos regulares para envio de boletim anexado",
      "Alunos REGULARES ativos",
    ].each do |nome|
      describe nome do
        before(:each) { @consulta = gravar_consulta_do_seed(nome) }

        def ativos_em(data)
          linhas(@consulta, data_consulta: data.to_s).pluck("name")
        end

        it "não lista a matrícula até o último dia do mês anterior ao da admissão (controle)" do
          expect(ativos_em(Date.new(2024, 2, 1))).to eq([])
          expect(ativos_em(Date.new(2024, 2, 29))).to eq([])
        end

        it "lista a matrícula a partir do dia 1 do mês da admissão" do
          listas = [1, 2, 15, 31].map { |dia| ativos_em(Date.new(2024, 3, dia)) }
          expect(listas).to eq([["Aluna Desligada"]] * 4)
        end

        it "lista a matrícula até o último dia do mês do desligamento" do
          listas = [1, 2, 15, 30].map { |dia| ativos_em(Date.new(2026, 4, dia)) }
          expect(listas).to eq([["Aluna Desligada"]] * 4)
        end

        it "não lista a matrícula a partir do dia 1 do mês seguinte (controle)" do
          expect(ativos_em(Date.new(2026, 5, 1))).to eq([])
        end

        it "lista a matrícula sem desligamento a partir da admissão, e não antes" do
          matricular("Aluna Ativa")
          expect(ativos_em(Date.new(2026, 5, 1))).to eq(["Aluna Ativa"])
          expect(ativos_em(Date.new(2024, 2, 29))).to eq([])
        end

        it "não lista a matrícula avulsa (controle)" do
          matricular("Aluna Ativa")
          avulsa = FactoryBot.create(:enrollment_status, name: "Avulso")
          matricular("Aluna Avulsa").update!(enrollment_status: avulsa)
          expect(ativos_em(Date.new(2026, 5, 1))).to eq(["Aluna Ativa"])
        end
      end
    end
  end

  # As funções de data destas consultas só existem no MariaDB, e o seed só as
  # carrega lá.
  if ActiveRecord::Base.connection.adapter_name == "Mysql2"
    describe "Alunos ativos em um determinado ano, com o respectivo status" do
      before(:each) do
        matricular("Aluna Ativa")
        @consulta = gravar_consulta_do_seed("Alunos ativos em um determinado ano, com o respectivo status")
      end

      def situacoes(ano)
        linhas(@consulta, ano: ano).to_h { |linha| [linha["nome"], linha.values_at("situação", "data de desligamento")] }
      end

      it "dá a data do desligamento em mês e ano" do
        expect(situacoes(2026)["Aluna Desligada"]).to eq(["Titulado", "04/2026"])
      end

      it "dá a matrícula sem desligamento no ano como ativa (controle)" do
        expect(situacoes(2026)["Aluna Ativa"]).to eq(["Aluno ativo", "N/A"])
        expect(situacoes(2025)["Aluna Desligada"]).to eq(["Aluno ativo", "N/A"])
      end
    end

    describe "Alunos estrangeiros ativos em determinado ano" do
      before(:each) do
        @nascimento = FactoryBot.create(:state, country: FactoryBot.create(:country, name: "Uruguai"))
        @consulta = gravar_consulta_do_seed("Alunos estrangeiros ativos em determinado ano")
      end

      def estrangeira(nome, admissao: Date.new(2024, 3, 1), desligamento: nil, nascimento: @nascimento)
        aluna = FactoryBot.create(:student, name: nome, birth_state: nascimento)
        matricula = FactoryBot.create(:enrollment, level: @nivel, enrollment_status: @regular, student: aluna,
          enrollment_number: "M-#{nome}", admission_date: admissao)
        FactoryBot.create(:dismissal, enrollment: matricula, date: desligamento) if desligamento
      end

      def ativas_em(ano)
        linhas(@consulta, ano: ano).pluck("NOME")
      end

      it "conta quem foi desligado no próprio ano, em qualquer mês" do
        estrangeira("Sai em janeiro", desligamento: Date.new(2026, 1, 1))
        estrangeira("Sai em junho", desligamento: Date.new(2026, 6, 1))
        estrangeira("Sai em dezembro", desligamento: Date.new(2026, 12, 1))

        expect(ativas_em(2026)).to contain_exactly("Sai em janeiro", "Sai em junho", "Sai em dezembro")
      end

      it "não conta quem foi desligado antes do ano (controle)" do
        estrangeira("Saiu em dezembro anterior", desligamento: Date.new(2025, 12, 1))

        expect(ativas_em(2026)).to eq([])
      end

      it "conta quem sai depois do ano ou não foi desligado (controle)" do
        estrangeira("Sai em janeiro seguinte", desligamento: Date.new(2027, 1, 1))
        estrangeira("Sem desligamento")

        expect(ativas_em(2026)).to contain_exactly("Sai em janeiro seguinte", "Sem desligamento")
      end

      it "conta quem entrou até dezembro do ano, e não quem entrou depois (controle)" do
        estrangeira("Entra em dezembro", admissao: Date.new(2026, 12, 1))
        estrangeira("Entra em janeiro seguinte", admissao: Date.new(2027, 1, 1))

        expect(ativas_em(2026)).to eq(["Entra em dezembro"])
      end

      it "não conta quem nasceu no Brasil (controle)" do
        brasil = FactoryBot.create(:state, country: FactoryBot.create(:country, name: "Brasil"))
        estrangeira("Brasileira", nascimento: brasil)

        expect(ativas_em(2026)).to eq([])
      end
    end
  end
end
