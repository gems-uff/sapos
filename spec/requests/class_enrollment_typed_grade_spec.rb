# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

module TypedGradeForm
  MENSAGEM = "Nota deve ser um número de 0 a 10 com no máximo uma casa decimal (por exemplo, 8,5)"

  def erros
    Nokogiri::HTML(response.body).css(".errorExplanation li").map { |li| li.text.strip }
  end

  def notas_nos_campos
    Nokogiri::HTML(response.body).css("input[name$='[grade]']").map { |campo| campo["value"] }
  end

  def nota_no_campo
    notas_nos_campos.first
  end
end

# A nota tem uma casa decimal e é guardada em décimos (ClassEnrollment#grade=).
# O texto que não é uma nota assim é recusado com mensagem, sem arredondar e sem
# gravar nota diferente da digitada, e o formulário volta com o que se digitou.
RSpec.describe "Nota digitada pelo professor da turma", type: :request do
  include TypedGradeForm

  before(:each) do
    FactoryBot.create(:custom_variable, variable: "professor_login_can_post_grades", value: "yes_all_semesters")
    professor = FactoryBot.create(:professor, email: "prof-nota-digitada@ic.uff.br")
    curso = FactoryBot.create(:course, course_type: FactoryBot.create(:course_type, has_score: true))
    turma = FactoryBot.create(:course_class, course: curso, professor: professor)
    @inscricao = FactoryBot.create(:class_enrollment, course_class: turma)
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_professor)], "prof-nota-digitada@ic.uff.br", "Prof", professor: professor
    )
  end

  def lancar(nota, situacao)
    put class_enrollment_path(@inscricao), params: {
      record: { situation: situacao, grade: nota, disapproved_by_absence: "0" }
    }
    @inscricao.reload
  end

  # Controles do cenário.
  ["8.5", "8,5"].each do |nota|
    it "grava 8,5 quando se digita #{nota}" do
      expect(lancar(nota, ClassEnrollment::APPROVED).grade).to eq(85)
    end
  end

  it "recusa a nota abaixo da minima com a situacao Aprovado" do
    lancar("1.5", ClassEnrollment::APPROVED)

    expect(@inscricao).to have_attributes(grade: nil, situation: ClassEnrollment::REGISTERED)
  end

  { "6.25" => ClassEnrollment::APPROVED, "1.50" => ClassEnrollment::APPROVED,
    "5,95" => ClassEnrollment::APPROVED, "abc" => ClassEnrollment::DISAPPROVED,
    "," => ClassEnrollment::DISAPPROVED, "-0.5" => ClassEnrollment::DISAPPROVED }.each do |texto, situacao|
    it "nao grava nada quando se digita #{texto.inspect} com a situacao #{situacao}" do
      lancar(texto, situacao)

      expect(@inscricao).to have_attributes(grade: nil, situation: ClassEnrollment::REGISTERED)
    end
  end

  ["8.50", "8,50"].each do |nota|
    it "grava 8,5 quando se digita #{nota}" do
      expect(lancar(nota, ClassEnrollment::APPROVED).grade).to eq(85)
    end
  end

  it "diz so que a nota tem uma casa decimal, sem os erros de nota ausente" do
    lancar("6.25", ClassEnrollment::APPROVED)

    expect(erros).to eq([TypedGradeForm::MENSAGEM])
    expect(nota_no_campo).to eq("6.25")
  end

  it "devolve como texto a marcacao digitada na nota" do
    lancar("<b>", ClassEnrollment::APPROVED)

    expect(nota_no_campo).to eq("<b>")
    expect(response.body).not_to include("<b>")
  end

  it "mantem a nota ja lancada quando a nova e recusada" do
    lancar("7.0", ClassEnrollment::APPROVED)

    expect(lancar("6.25", ClassEnrollment::APPROVED).grade).to eq(70)
    expect(nota_no_campo).to eq("6.25")
  end
end

# Toda tela com o campo da nota recusa do mesmo jeito.
RSpec.describe "Nota digitada nas outras telas que gravam nota", type: :request do
  include TypedGradeForm

  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-nota-digitada@ic.uff.br", "Adm")
    curso = FactoryBot.create(:course, course_type: FactoryBot.create(:course_type, has_score: true))
    @turma = FactoryBot.create(:course_class, course: curso)
    @inscricao = FactoryBot.create(:class_enrollment, course_class: @turma)
  end

  def campos(nota, inscricao = @inscricao)
    { id: inscricao.id, situation: ClassEnrollment::APPROVED, grade: nota, disapproved_by_absence_to_view: "0" }
  end

  telas = {
    "edicao da turma" => ->(nota) {
      put course_class_path(@turma), params: {
        record: { class_enrollments: { @inscricao.id.to_s => campos(nota) } }
      }
    },
    "edicao da matricula" => ->(nota) {
      put enrollment_path(@inscricao.enrollment), params: {
        record: { class_enrollments: { @inscricao.id.to_s => campos(nota) } }
      }
    },
  }

  telas.each do |tela, enviar|
    it "grava a nota com uma casa na #{tela}" do
      instance_exec("8,5", &enviar)

      expect(@inscricao.reload).to have_attributes(grade: 85, situation: ClassEnrollment::APPROVED)
    end

    it "recusa a segunda casa na #{tela} e devolve o que se digitou" do
      instance_exec("6.25", &enviar)

      expect(erros).to include(TypedGradeForm::MENSAGEM)
      expect(nota_no_campo).to eq("6.25")
      expect(@inscricao.reload).to have_attributes(grade: nil, situation: ClassEnrollment::REGISTERED)
    end
  end

  # So a nota muda: nada no registro denuncia a recusa alem do proprio erro.
  it "recusa a nota na edicao da turma quando so ela mudou" do
    @inscricao.update!(grade: 70, situation: ClassEnrollment::APPROVED)
    instance_exec("6.25", &telas["edicao da turma"])

    expect(erros).to include(TypedGradeForm::MENSAGEM)
    expect(@inscricao.reload.grade).to eq(70)
  end

  it "nao grava as outras notas da turma, e devolve todas, quando uma e recusada" do
    outra = FactoryBot.create(:class_enrollment, course_class: @turma)
    put course_class_path(@turma), params: {
      record: { class_enrollments: {
        @inscricao.id.to_s => campos("6.25"), outra.id.to_s => campos("9.0", outra)
      } }
    }

    expect(notas_nos_campos).to include("6.25", "9.0")
    expect([@inscricao, outra].map { |inscricao| inscricao.reload.grade }).to eq([nil, nil])
  end

  # A lista abre o formulario por JavaScript, e a recusa volta como script.
  it "devolve a recusa tambem no envio por JavaScript" do
    put course_class_path(@turma), xhr: true, params: {
      record: { class_enrollments: { @inscricao.id.to_s => campos("6.25") } }
    }

    expect(response.media_type).to eq("text/javascript")
    expect(response.body).to include(TypedGradeForm::MENSAGEM).and include('value=\\"6.25\\"')
  end

  it "recusa a segunda casa na inscricao acrescentada na edicao da matricula" do
    matricula = FactoryBot.create(:enrollment)
    acrescentar = ->(nota) {
      put enrollment_path(matricula), params: { record: { class_enrollments: { "1" => {
        course_class: @turma.id, situation: ClassEnrollment::APPROVED, grade: nota
      } } } }
    }

    expect { acrescentar.call("6.25") }.not_to change(ClassEnrollment, :count)
    expect(erros).to include(TypedGradeForm::MENSAGEM)
    expect(notas_nos_campos).to include("6.25")
    expect { acrescentar.call("8,5") }.to change { matricula.class_enrollments.pluck(:grade) }.from([]).to([85])
  end

  # Matricula nova com uma inscricao em disciplina no subformulario.
  def matricula_com_nota(nota)
    {
      enrollment_number: "M-nota-digitada", level: FactoryBot.create(:level).id,
      enrollment_status: FactoryBot.create(:enrollment_status).id,
      "admission_date(1i)" => "2024", "admission_date(2i)" => "1", "admission_date(3i)" => "1",
      class_enrollments: { "1" => { course_class: @turma.id, situation: ClassEnrollment::APPROVED, grade: nota } }
    }
  end

  def notas_da_matricula_nova
    Enrollment.find_by(enrollment_number: "M-nota-digitada")&.class_enrollments&.pluck(:grade)
  end

  it "recusa a segunda casa na criacao da matricula" do
    aluno = FactoryBot.create(:student)
    criar = ->(nota) {
      post enrollments_path, params: { record: matricula_com_nota(nota).merge(student: aluno.id) }
    }

    criar.call("6.25")
    expect(erros).to include(TypedGradeForm::MENSAGEM)
    expect(notas_nos_campos).to include("6.25")
    expect(notas_da_matricula_nova).to be_nil

    criar.call("8,5")
    expect(notas_da_matricula_nova).to eq([85])
  end

  it "recusa a segunda casa no mapeamento de candidato em aluno e matricula" do
    candidatura = FactoryBot.create(:admission_application)
    mapear = ->(nota) {
      post map_student_form_create_update_admission_application_path(candidatura), params: {
        record_student: { name: "Aluna Mapeada", cpf: "cpf-nota-digitada" },
        record_enrollment: matricula_com_nota(nota)
      }
    }

    expect { mapear.call("6.25") }.not_to change(Student, :count)
    expect(response.body).to include(TypedGradeForm::MENSAGEM)
    expect(notas_nos_campos).to include("6.25")
    expect(notas_da_matricula_nova).to be_nil

    mapear.call("8,5")
    expect(notas_da_matricula_nova).to eq([85])
  end

  it "recusa a segunda casa na criacao da inscricao" do
    matricula = FactoryBot.create(:enrollment)
    criar = ->(nota) {
      post class_enrollments_path, params: { record: {
        enrollment: matricula.id, course_class: @turma.id, situation: ClassEnrollment::APPROVED, grade: nota
      } }
    }

    expect { criar.call("6.25") }.not_to change(ClassEnrollment, :count)
    expect(erros).to eq([TypedGradeForm::MENSAGEM])
    expect(nota_no_campo).to eq("6.25")
    expect { criar.call("8,5") }.to change { matricula.class_enrollments.pluck(:grade) }.from([]).to([85])
  end
end
