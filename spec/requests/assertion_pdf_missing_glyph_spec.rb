# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O caractere que falta na fonte do texto sai por uma fonte de reserva; o que
# nenhuma tem sai como o quadrado de "caractere ausente". Com fonte padrão do PDF
# (Helvetica, Times), que não vai dentro do arquivo, ele levantaria
# Prawn::Errors::IncompatibleStringEncoding e o documento não sairia.
RSpec.describe "PDF com caractere que nenhuma fonte tem", type: :request do
  include_context "consulta somente-leitura na conexao do teste"

  before(:each) do
    query = Query.new(
      name: "nome_por_matricula",
      sql: "select students.name as nome from enrollments " \
        "inner join students on students.id = enrollments.student_id " \
        "where enrollment_number = :matricula_aluno"
    )
    query.params.build(name: "matricula_aluno", value_type: "String", default_value: "")
    query.save!
    @assertion = Assertion.create!(
      name: "Declaracao", query: query, template_type: "Liquid", assertion_template: "Aluno: {{ nome }}"
    )
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.fonte@ic.uff.br", "Adm")
  end

  def enrollment_of(name)
    FactoryBot.create(:enrollment, enrollment_number: "M-FONTE", student: FactoryBot.create(:student, name: name))
  end

  def generate_assertion
    get override_signature_assertion_pdf_assertion_path(
      @assertion, signature_type: "no_signature", query_params: { matricula_aluno: "M-FONTE" }, format: :pdf
    )
  end

  def printed_text
    PDF::Reader.new(StringIO.new(response.body)).pages.map(&:text).join("\n")
  end

  it "gera a declaração com caractere de uma fonte de reserva (controle)" do
    enrollment_of("Aluna Ω")
    generate_assertion
    expect(response).to have_http_status(:ok)
  end

  it "gera o boletim com caractere que nenhuma fonte tem (controle)" do
    get grades_report_pdf_enrollment_path(enrollment_of("Aluna 李"), format: :pdf)
    expect(response).to have_http_status(:ok)
  end

  it "gera a declaração com caractere que nenhuma fonte tem" do
    enrollment_of("Aluna 李")
    generate_assertion
    expect(response).to have_http_status(:ok)
    expect(printed_text).to include("Aluno: Aluna")
  end

  it "gera a declaração com o caractere em negrito e itálico" do
    @assertion.update!(assertion_template: "<b>{{ nome }}</b> <i>{{ nome }}</i> <b><i>{{ nome }}</i></b> fim")
    enrollment_of("Aluna 李")
    generate_assertion
    expect(response).to have_http_status(:ok)
    expect(printed_text).to include("fim")
  end

  # O modelo da declaração pode pedir a fonte pelo nome.
  it "gera a declaração cujo modelo pede uma fonte padrão do PDF" do
    @assertion.update!(assertion_template: %w[Courier Helvetica Times-Roman].map { |font|
      "<font name=\"#{font}\">{{ nome }} <b>{{ nome }}</b></font>"
    }.join(" ") + " fim")
    enrollment_of("Aluna 李")
    generate_assertion
    expect(response).to have_http_status(:ok)
    expect(printed_text).to include("fim")
  end

  it "gera o documento com o caractere no texto do cabeçalho" do
    ReportConfiguration.create!(
      name: "Cabecalho", text: "Programa 李 Ω", signature_type: :no_signature, use_at_report: true,
      order: 1, x: 0, y: 0, scale: 1
    )
    get to_pdf_advisements_path(format: :pdf)
    expect(response).to have_http_status(:ok)
    expect(printed_text).to match(/Programa .+ Ω/)
  end

  it "gera o quadro de horários com o caractere no texto da variável" do
    FactoryBot.create(:custom_variable, variable: "class_schedule_text", value: "Aulas no bloco 李 Ω")
    get class_schedule_pdf_class_schedule_path(FactoryBot.create(:class_schedule), format: :pdf)
    expect(response).to have_http_status(:ok)
    expect(printed_text).to match(/Aulas no bloco .+ Ω/)
  end

  it "gera o resumo da turma com o caractere no nome do professor" do
    course_class = FactoryBot.create(:course_class, professor: FactoryBot.create(:professor, name: "Docente 李 Ω"))
    get summary_pdf_course_class_path(course_class, format: :pdf)
    expect(response).to have_http_status(:ok)
    expect(printed_text).to match(/Docente .+ Ω/)
  end

  it "imprime o nome do professor sem o caractere de controle que veio com ele" do
    course_class = FactoryBot.create(:course_class, professor: FactoryBot.create(:professor, name: "Do\u0002cente Inventado"))
    get summary_pdf_course_class_path(course_class, format: :pdf)
    expect(response).to have_http_status(:ok)
    expect(printed_text).to include("Docente Inventado")
  end
end
