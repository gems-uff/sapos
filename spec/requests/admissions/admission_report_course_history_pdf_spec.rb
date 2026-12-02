# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O PDF completo do edital desenha as células com inline_format: um "<" no nome
# da disciplina vira marcação do Prawn. A seção de disciplinas cursadas (issue
# #516) leva o nome da disciplina para a célula, e ele tem de sair como texto,
# como o histórico já faz (name_with_class_formated_to_reports).
RSpec.describe "Admissions::AdmissionProcesses: disciplinas cursadas no PDF completo", type: :request do
  before(:each) do
    @role_adm = FactoryBot.create(:role_administrador)
    sign_in create_confirmed_user([@role_adm], "disciplinas_pdf@ic.uff.br")

    template = create_admission_template("Inscrição com CPF", {
      "cpf" => { field_type: Admissions::FormField::STUDENT_FIELD, configuration: { "field" => "cpf" } },
    })
    @process = create_closed_admission_process(template, simple_url: "disciplinas-pdf")
    @student = FactoryBot.create(:student, cpf: "529.982.247-25")
    @enrollment = FactoryBot.create(:enrollment, student: @student)
    @course_type = FactoryBot.create(:course_type, has_score: true)
    create_application(@process, name: "Ana", fields: { "cpf" => "529.982.247-25" })
  end

  def cursou(course_name)
    course = FactoryBot.create(:course, name: course_name, course_type: @course_type)
    course_class = FactoryBot.create(:course_class, course: course, year: 2026, semester: 1)
    FactoryBot.create(
      :class_enrollment, enrollment: @enrollment, course_class: course_class,
      situation: ClassEnrollment::APPROVED, grade: 90
    )
  end

  it "escreve como texto o '<' do nome da disciplina" do
    cursou("Tópicos <IA> & Dados")
    get complete_pdf_admission_process_path(@process, format: :pdf)
    expect(response).to have_http_status(:ok)
    expect(pdf_representation(response.body)).to include("Tópicos <IA> & Dados (2026/1): 9,0")
  end

  it "gera o PDF quando o nome da disciplina parece uma marcação de fonte" do
    cursou("Tópicos <font name='x'>avançados</font>")
    get complete_pdf_admission_process_path(@process, format: :pdf)
    expect(response).to have_http_status(:ok)
    expect(pdf_representation(response.body)).to include("<font name='x'>avançados</font>")
  end
end
