# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A inscrição marcada "Não contabilizar nota" fica fora do CR do boletim
# (Enrollment#gpr_by_semester e #total_gpr). Seis consultas do seed que calculam
# o CR não olham a marca. A nota dessa inscrição pode ficar em branco, e aí os
# créditos entram na divisão sem nota nenhuma na soma.
#
# A suíte não carrega os seeds. O spec lê a consulta no arquivo, grava-a como o
# seed grava e a executa por Query#execute.
RSpec.describe "CR das consultas do seed e CR do boletim", type: :request do
  include_context "consulta somente-leitura na conexao do teste"

  def gravar_consulta_do_seed(nome)
    seed = Rails.root.join("db/seeds/02.reports_notifications.rb").read
    item = seed[/^( +)(\{ name: "#{Regexp.escape(nome)}",\n.*?^\1\}),$/m, 2]
    raise "a consulta não está mais no seed com este nome: #{nome}" if item.nil?
    Query.create!(eval(item).except(:params, :notifications)) # rubocop:disable Security/Eval
  end

  # Aluno regular e bolsista, que é o que as seis consultas pedem entre si.
  def matricular(nivel, admissao)
    nivel = FactoryBot.create(:level, name: nivel)
    @matricula = FactoryBot.create(:enrollment, level: nivel, admission_date: admissao,
      enrollment_status: FactoryBot.create(:enrollment_status, name: "Regular"))
    bolsa = FactoryBot.create(:scholarship, level: nivel, start_date: admissao, end_date: admissao + 4.years)
    FactoryBot.create(:scholarship_duration, scholarship: bolsa, enrollment: @matricula,
      start_date: admissao, end_date: admissao + 2.years)
  end

  def cursar(situacao, nota, nao_contabilizar: false)
    curso = FactoryBot.create(:course, credits: 4, course_type: FactoryBot.create(:course_type, has_score: true))
    FactoryBot.create(:class_enrollment, enrollment: @matricula, situation: situacao, grade: nota,
      grade_not_count_in_gpr: nao_contabilizar,
      course_class: FactoryBot.create(:course_class, course: curso, year: 2024, semester: 1))
  end

  def linhas(consulta)
    resultado = consulta.execute
    resultado[:rows].map { |linha| resultado[:columns].zip(linha).to_h }
  end

  describe "o boletim (controle)" do
    before(:each) do
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-cr@ic.uff.br", "Adm")
      matricular("Mestrado", Date.new(2024, 3, 1))
      cursar(ClassEnrollment::APPROVED, 80)
    end

    def cr_total
      get grades_report_pdf_enrollment_path(@matricula, format: :pdf)
      expect(response).to have_http_status(:ok)
      pdf_representation(response.body)[/TOTAL +(\S+)/, 1]
    end

    it "não muda o CR com a disciplina marcada, com ou sem nota" do
      expect(cr_total).to eq("8.0")
      cursar(ClassEnrollment::APPROVED, 100, nao_contabilizar: true)
      expect(cr_total).to eq("8.0")
      cursar(ClassEnrollment::APPROVED, nil, nao_contabilizar: true)
      expect(cr_total).to eq("8.0")
    end
  end

  # A data de admissão é a que está escrita nas duas consultas da Nota 10.
  {
    "Lista de maiores CR de mestrado" => ["Mestrado", Date.new(2022, 8, 1)],
    "Lista de maiores CR de doutorado" => ["Doutorado", Date.new(2020, 8, 1)],
    "Candidatos à Bolsa de MESTRADO NOTA 10" => ["Mestrado", Date.new(2022, 8, 1)],
    "Candidatos à bolsa de DOUTORADO NOTA 10" => ["Doutorado", Date.new(2020, 8, 1)],
    "Lista de bolsistas de doutorado de maior CR" => ["Doutorado", Date.new(2020, 8, 1)],
  }.each do |nome, (nivel, admissao)|
    describe nome do
      before(:each) do
        matricular(nivel, admissao)
        cursar(ClassEnrollment::APPROVED, 80)
        @consulta = gravar_consulta_do_seed(nome)
      end

      def crs
        linhas(@consulta).map { |linha| linha["cr"].to_f }
      end

      it "dá o CR do boletim quando nenhuma disciplina está marcada (controle)" do
        expect(crs).to eq([8.0])
        expect(@matricula.total_gpr).to eq(80)
      end

      it "não conta no CR a nota da disciplina marcada", pending: "issue #849" do
        cursar(ClassEnrollment::APPROVED, 100, nao_contabilizar: true)
        expect(crs).to eq([8.0])
      end

      it "não baixa o CR com a disciplina marcada e sem nota", pending: "issue #849" do
        cursar(ClassEnrollment::APPROVED, nil, nao_contabilizar: true)
        expect(crs).to eq([8.0])
      end
    end
  end

  # Esta arredonda o CR para cima; por isso a comparação é com a linha que ela dá
  # antes da disciplina marcada, e não com o número do boletim.
  describe "Histórico de Jubilados com CR < 6" do
    before(:each) do
      matricular("Mestrado", Date.new(2024, 3, 1))
      cursar(ClassEnrollment::DISAPPROVED, 50)
      # O desligamento é recusado a quem tem bolsa em vigor.
      @matricula.scholarship_durations.destroy_all
      motivo = FactoryBot.create(:dismissal_reason, name: "Rendimento")
      FactoryBot.create(:dismissal, enrollment: @matricula.reload, date: Date.new(2024, 9, 1), dismissal_reason: motivo)
      @consulta = gravar_consulta_do_seed("Histórico de Jubilados com CR < 6")
      @cr_antes = crs
    end

    def crs
      linhas(@consulta).map { |linha| linha["cr_periodo"].to_f }
    end

    it "lista quem foi desligado por rendimento com CR abaixo de 6 no período (controle)" do
      expect(@cr_antes).to contain_exactly(be_between(5.0, 5.1))
      expect(@matricula.gpr_by_semester(2024, 1)).to eq(50)
    end

    it "não tira da lista quem tem outra disciplina, marcada, com nota alta", pending: "issue #849" do
      cursar(ClassEnrollment::APPROVED, 100, nao_contabilizar: true)
      expect(crs).to eq(@cr_antes)
    end

    it "não baixa o CR com a disciplina marcada e sem nota", pending: "issue #849" do
      cursar(ClassEnrollment::APPROVED, nil, nao_contabilizar: true)
      expect(crs).to eq(@cr_antes)
    end
  end
end
