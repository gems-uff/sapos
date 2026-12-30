# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# As consultas do seed que perguntam quem é bolsista em :data_consulta.
#
# A alocação é ativa do início ao último dia do mês do seu fim, que é a Data de
# Encerramento, se houver, ou a data limite: a regra de ScholarshipDuration#active?.
# As consultas comparam só "end_date > :data_consulta" e "cancel_date IS NULL".
#
# A suíte não carrega os seeds. O spec lê a consulta no arquivo, grava-a como o
# seed grava e a executa por Query#execute.
RSpec.describe "Consultas do seed que perguntam quem é bolsista numa data" do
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

  # Duas matrículas do nível, uma com orientador e outra sem: as consultas de
  # orientadores as leem em metades diferentes do UNION. As duas estão numa turma
  # do semestre 2026/1 e têm uma reprovação no semestre anterior, que é o que as
  # outras consultas pedem.
  def preparar(nome, nivel)
    @consulta = gravar_consulta_do_seed(nome)
    @nivel = FactoryBot.create(:level, name: nivel)
    regular = FactoryBot.create(:enrollment_status, name: "Regular")
    curso = FactoryBot.create(:course, credits: 4, course_type: FactoryBot.create(:course_type, has_score: true))
    atual = FactoryBot.create(:course_class, course: curso, year: 2026, semester: 1)
    anterior = FactoryBot.create(:course_class, course: curso, year: 2025, semester: 2)
    @matriculas = todas.map do |aluna|
      matricula = FactoryBot.create(:enrollment, level: @nivel, enrollment_status: regular, enrollment_number: aluna,
        student: FactoryBot.create(:student, name: aluna), admission_date: Date.new(2025, 3, 1))
      FactoryBot.create(:class_enrollment, enrollment: matricula, course_class: atual)
      FactoryBot.create(:class_enrollment, enrollment: matricula, course_class: anterior,
        situation: ClassEnrollment::DISAPPROVED, grade: 30)
      matricula
    end
    credenciamento = FactoryBot.create(:advisement_authorization, level: @nivel, start_date: Date.new(2020, 1, 1))
    FactoryBot.create(:advisement, enrollment: @matriculas.first, professor: credenciamento.professor)
  end

  def todas
    ["Aluna com orientador", "Aluna sem orientador"]
  end

  def alocar(inicio: Date.new(2026, 1, 1), limite: Date.new(2026, 6, 1), encerramento: nil)
    @matriculas.each do |matricula|
      bolsa = FactoryBot.create(:scholarship, level: @nivel,
        start_date: Date.new(2026, 1, 1), end_date: Date.new(2027, 12, 1))
      FactoryBot.create(:scholarship_duration, scholarship: bolsa, enrollment: matricula,
        start_date: inicio, end_date: limite, cancel_date: encerramento)
    end
  end

  def listadas(data)
    pedidos = { data_consulta: data.to_s, ano_semestre_atual: 2026, numero_semestre_atual: 1 }
    resultado = @consulta.execute(pedidos.slice(*@consulta.params.map { |param| param.name.to_sym }))
    nome = resultado[:columns].index("name")
    resultado[:rows].map { |linha| linha[nome] }.sort
  end

  {
    "CHECK INSCRIÇÃO - Alunos bolsistas cursando menos créditos do que o determinado" => "Mestrado",
    "CHECK INSCRIÇÃO - Alunos não bolsistas cursando menos créditos do que o determinado" => "Mestrado",
    "Bolsistas de Doutorado e Orientadores" => "Doutorado",
    "Bolsistas de Mestrado e Orientadores" => "Mestrado",
    "CHECK BOLSA: Alunos bolsistas com pelo menos 1 reprovação" => "Mestrado",
  }.each do |nome, nivel|
    describe nome do
      before(:each) { preparar(nome, nivel) }

      # Quem a consulta dá como bolsista: a de não bolsistas lista o complemento.
      define_method(:bolsistas_em) do |data|
        nome.include?("não bolsistas") ? todas - listadas(data) : listadas(data)
      end

      it "não conta quem nunca teve bolsa (controle)" do
        expect(bolsistas_em(Date.new(2026, 3, 15))).to eq([])
      end

      describe "com a alocação de janeiro a junho" do
        before(:each) { alocar }

        it "conta até a véspera do último dia e deixa de contar em julho (controle)" do
          expect(bolsistas_em(Date.new(2026, 3, 15))).to eq(todas)
          expect(bolsistas_em(Date.new(2026, 6, 29))).to eq(todas)
          expect(bolsistas_em(Date.new(2026, 7, 1))).to eq([])
        end

        it "conta no último dia da bolsa", pending: "issue #848" do
          expect(bolsistas_em(Date.new(2026, 6, 30))).to eq(todas)
        end
      end

      describe "com a mesma alocação encerrada em abril" do
        before(:each) { alocar(encerramento: Date.new(2026, 4, 1)) }

        it "não conta depois do mês do encerramento (controle)" do
          expect(bolsistas_em(Date.new(2026, 5, 1))).to eq([])
          expect(bolsistas_em(Date.new(2026, 6, 15))).to eq([])
        end

        it "conta antes do encerramento", pending: "issue #848" do
          expect(bolsistas_em(Date.new(2026, 3, 15))).to eq(todas)
        end

        it "conta até o último dia do mês do encerramento", pending: "issue #848" do
          expect(bolsistas_em(Date.new(2026, 4, 30))).to eq(todas)
        end
      end

      describe "com a alocação de agosto a dezembro" do
        before(:each) { alocar(inicio: Date.new(2026, 8, 1), limite: Date.new(2026, 12, 1)) }

        it "conta a partir do dia 1 de agosto (controle)" do
          expect(bolsistas_em(Date.new(2026, 8, 1))).to eq(todas)
        end

        it "não conta antes de a bolsa começar", pending: "issue #848" do
          expect(bolsistas_em(Date.new(2026, 7, 31))).to eq([])
        end
      end
    end
  end
end
