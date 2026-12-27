# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O corpo da declaração é escrito em Times-Roman, fonte embutida do PDF. O
# caractere que ela não tem sai por uma fonte de reserva; o que nenhuma tem
# levanta Prawn::Errors::IncompatibleStringEncoding. O boletim, escrito com
# fonte TTF, imprime a mesma matrícula.
RSpec.describe "Declaração com caractere que nenhuma fonte do PDF tem", type: :request do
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

  it "gera a declaração com caractere de uma fonte de reserva (controle)" do
    enrollment_of("Aluna Ω")
    generate_assertion
    expect(response).to have_http_status(:ok)
  end

  it "gera o boletim com caractere que nenhuma fonte tem (controle)" do
    get grades_report_pdf_enrollment_path(enrollment_of("Aluna 李"), format: :pdf)
    expect(response).to have_http_status(:ok)
  end

  it "gera a declaração com caractere que nenhuma fonte tem", pending: "issue #654" do
    enrollment_of("Aluna 李")
    generate_assertion
    expect(response).to have_http_status(:ok)
  end
end
