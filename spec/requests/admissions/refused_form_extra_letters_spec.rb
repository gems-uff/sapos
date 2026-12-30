# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# AdmissionApplication#prepare_missing_letters completa a página até o mínimo
# de cartas do processo contando só as gravadas. No envio recusado, as que o
# candidato acabou de preencher ainda não estão no banco, e a página volta com
# elas e mais uma linha em branco para cada uma. A recusa aqui vem do campo
# obrigatório só com espaço, que o navegador aceita e o servidor não.
RSpec.describe "Cartas de recomendação no envio recusado por validação", type: :request do
  before(:each) do
    allow(Notifier).to receive(:send_emails).and_return([])

    inscricao = create_admission_template("Inscricao", {
      "Dado" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } }
    })
    carta = create_admission_template(
      "Carta", { "Texto" => Admissions::FormField::STRING }, template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
    )
    @processo = create_closed_admission_process(
      inscricao, simple_url: "cartas-a-mais", require_session: false, end_date: Date.current + 1.day,
      edit_date: Date.current + 5.days, letter_template: carta, min_letters: 2, max_letters: 3
    )
  end

  def cartas_na(pagina)
    pagina.css("input[name^='record[letter_requests_attributes]'][name$='[email]']").map { |campo| campo["value"].to_s }
  end

  def inscrever(dado:, cartas:)
    post admission_apply_index_path(admission_id: @processo.simple_id), params: { record: {
      name: "Candidata", email: "candidata@example.com",
      filled_form_attributes: {
        form_template_id: @processo.form_template_id, enable_submission: "1",
        fields_attributes: { "0" => { form_field_id: @processo.form_template.fields.sole.id, value: dado } },
      },
      letter_requests_attributes: cartas.each_with_index.to_h do |email, i|
        [i.to_s, { name: "Pessoa #{i}", email: email, telephone: "" }]
      end,
    } }
  end

  # Controles do cenário.
  it "abre a inscrição nova com as linhas do mínimo" do
    get new_admission_apply_path(admission_id: @processo.simple_id)

    expect(cartas_na(Nokogiri::HTML(response.body))).to eq(["", ""])
  end

  it "grava as duas cartas quando o envio é aceito" do
    inscrever(dado: "x", cartas: %w[um@example.com dois@example.com])

    expect(response).to have_http_status(:redirect)
    expect(Admissions::LetterRequest.order(:id).map(&:email)).to eq(%w[um@example.com dois@example.com])
  end

  it "volta só com as cartas preenchidas quando elas já dão o mínimo", pending: "issue #839" do
    inscrever(dado: " ", cartas: %w[um@example.com dois@example.com])

    expect(response).to have_http_status(:ok)
    expect(cartas_na(pagina_devolvida)).to eq(%w[um@example.com dois@example.com])
  end

  it "completa só o que falta para o mínimo", pending: "issue #839" do
    inscrever(dado: " ", cartas: %w[um@example.com])

    expect(response).to have_http_status(:ok)
    expect(cartas_na(pagina_devolvida)).to eq(["um@example.com", ""])
  end
end
