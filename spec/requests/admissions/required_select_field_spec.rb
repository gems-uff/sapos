# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O select obrigatorio e exigido no navegador (required do HTML5) e conferido de
# novo no servidor.
#
# O campo de radio nao usa o required do HTML5: registra validacao propria em
# customFormValidations.
RSpec.describe "Admissions required select field", type: :request do
  def processo_com(simple_url, configuration)
    template = FactoryBot.create(:form_template, name: "Inscrição")
    FactoryBot.create(
      :form_field, form_template: template, name: "Cota",
      field_type: Admissions::FormField::SELECT,
      configuration: configuration.to_json
    )
    FactoryBot.create(
      :admission_process, name: "Mestrado 2026.2",
      simple_url:, form_template: template,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days,
      edit_date: Date.current + 20.days
    )
  end

  def select_do(processo)
    open_application_form(processo)
    Nokogiri::HTML(response.body).css("select").find do |s|
      s["name"].to_s.end_with?("[value]")
    end
  end

  VALORES = ["Ampla concorrência", "Cotas"].freeze

  it "marks a required select as required" do
    processo = processo_com(
      "mestrado-select-obrigatorio", { values: VALORES, required: true }
    )

    expect(select_do(processo)["required"]).to be_present
  end

  # Controle. Sem ele, passar a marcar required em todo select passaria batido.
  it "leaves an optional select without the browser requirement" do
    processo = processo_com(
      "mestrado-select-opcional", { values: VALORES, required: false }
    )

    expect(select_do(processo)["required"]).to be_nil
  end

  it "still refuses a blank select on the server" do
    processo = processo_com(
      "mestrado-select-servidor", { values: VALORES, required: true }
    )
    campo = processo.form_template.fields.first

    application = submit_application(processo, filled_form_attributes: {
      enable_submission: "1", fields_attributes: { "0" => { form_field_id: campo.id, value: "" } }
    })

    expect(application.filled_form.is_filled).to be(false)
  end
end
