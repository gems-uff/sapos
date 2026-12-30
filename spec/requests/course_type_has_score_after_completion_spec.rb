# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A marca "Tem nota" fica no tipo de disciplina e vale para as inscrições já
# concluídas. A conclusão sem nota numa disciplina de tipo sem nota passa a
# contar créditos no CR (Enrollment#gpr_by_semester e #total_gpr) quando alguém
# marca o tipo ou dá à disciplina um tipo que tem nota: o efeito é o de uma nota
# zero. Desmarcar tira do CR a nota já lançada.
RSpec.describe "Mudar se a disciplina tem nota depois de concluida", type: :request do
  include_context "consulta somente-leitura na conexao do teste"

  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-tipo-nota@ic.uff.br", "Adm")
    @matricula = FactoryBot.create(:enrollment, admission_date: Date.new(2024, 3, 1))
    @tipo_com_nota = FactoryBot.create(:course_type, name: "Disciplina", has_score: true)
    @tipo_sem_nota = FactoryBot.create(:course_type, name: "Estágio", has_score: false)
    @com_nota = FactoryBot.create(:course, code: "TOPICOS", credits: 4, course_type: @tipo_com_nota)
    @sem_nota = FactoryBot.create(:course, code: "ESTAGIO", credits: 4, course_type: @tipo_sem_nota)
  end

  def cursar(disciplina, situacao, nota)
    turma = FactoryBot.create(:course_class, course: disciplina, year: 2024, semester: 1)
    FactoryBot.create(:class_enrollment, enrollment: @matricula, course_class: turma, situation: situacao, grade: nota)
  end

  # Os dois formulários, com os campos que cada tela manda.
  def gravar_tipo(tipo, tem_nota)
    patch course_type_path(tipo), params: { record: {
      name: tipo.name, has_score: tem_nota, schedulable: "0", show_class_name: "0",
      allow_multiple_classes: "1", on_demand: "0"
    } }
  end

  def gravar_disciplina(disciplina, tipo)
    patch course_path(disciplina), params: { record: {
      name: disciplina.name, code: disciplina.code, credits: disciplina.credits, workload: disciplina.workload,
      course_research_areas: { "0" => "" }, course_research_lines: { "0" => "" },
      content: "", course_type: tipo.id, available: "1"
    } }
  end

  def linhas(caminho)
    get caminho
    expect(response).to have_http_status(:ok)
    pdf_representation(response.body).lines.map(&:squish)
  end

  # A linha TOTAL do boletim: o CR, se houver, os créditos e a carga horária.
  def total_do_boletim
    linhas(grades_report_pdf_enrollment_path(@matricula, format: :pdf)).grep(/\ATOTAL/).first
  end

  def disciplina_no_historico(codigo)
    linhas(academic_transcript_pdf_enrollment_path(@matricula, format: :pdf)).grep(/\A#{codigo}/).first
  end

  {
    "marcando Tem nota no tipo" => -> { gravar_tipo(@tipo_sem_nota, "1") },
    "trocando o tipo da disciplina" => -> { gravar_disciplina(@sem_nota, @tipo_com_nota) },
  }.each do |caminho, mudanca|
    describe caminho do
      define_method(:mudar) { instance_exec(&mudanca) }

      it "a disciplina ainda nao concluida passa a ter nota, e o CR nao muda (controle)" do
        cursar(@com_nota, ClassEnrollment::APPROVED, 90)
        cursar(@sem_nota, ClassEnrollment::REGISTERED, nil)
        expect(total_do_boletim).to eq("TOTAL 9.0 4 68h")

        mudar

        expect(response).to have_http_status(:redirect)
        expect(@sem_nota.reload.course_type.has_score).to be(true)
        expect(total_do_boletim).to eq("TOTAL 9.0 4 68h")
      end

      describe "com o aluno ja aprovado sem nota" do
        before(:each) do
          @conclusao = cursar(@sem_nota, ClassEnrollment::APPROVED, nil)
        end

        it "antes da mudanca o CR e so o da disciplina com nota (controle)" do
          cursar(@com_nota, ClassEnrollment::APPROVED, 90)
          expect(total_do_boletim).to eq("TOTAL 9.0 8 136h")
          expect(@matricula.total_gpr).to eq(90)
          expect(disciplina_no_historico("ESTAGIO")).to include(" AP ")
        end

        it "nao baixa o CR", pending: "issue #851" do
          cursar(@com_nota, ClassEnrollment::APPROVED, 90)
          mudar
          expect([@matricula.total_gpr, total_do_boletim]).to eq([90, "TOTAL 9.0 8 136h"])
        end

        it "nao da CR zero a quem so tem essa disciplina", pending: "issue #851" do
          mudar
          expect([@matricula.total_gpr, total_do_boletim]).to eq([nil, "TOTAL 4 68h"])
        end

        it "nao tira o AP do historico", pending: "issue #851" do
          mudar
          expect(disciplina_no_historico("ESTAGIO")).to include(" AP ")
        end

        it "nao deixa a inscricao invalida", pending: "issue #851" do
          mudar
          expect(ClassEnrollment.find(@conclusao.id)).to be_valid
        end
      end
    end
  end

  it "nao baixa o CR de quem foi reprovado sem nota", pending: "issue #851" do
    cursar(@com_nota, ClassEnrollment::APPROVED, 90)
    cursar(@sem_nota, ClassEnrollment::DISAPPROVED, nil)
    gravar_tipo(@tipo_sem_nota, "1")
    expect(@matricula.total_gpr).to eq(90)
  end

  describe "no sentido contrario, desmarcando Tem nota" do
    before(:each) do
      cursar(@com_nota, ClassEnrollment::APPROVED, 90)
    end

    it "a nota lancada sai no boletim e no historico (controle)" do
      expect(total_do_boletim).to eq("TOTAL 9.0 4 68h")
      expect(disciplina_no_historico("TOPICOS")).to include(" 9.0 ")
    end

    it "nao tira a nota lancada do CR nem do historico", pending: "issue #851" do
      gravar_tipo(@tipo_com_nota, "0")
      expect(total_do_boletim).to eq("TOTAL 9.0 4 68h")
      expect(disciplina_no_historico("TOPICOS")).to include(" 9.0 ")
    end
  end
end
