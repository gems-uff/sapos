# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: o formulario da carta de recomendacao confere no navegador, como
# o da inscricao, o que as validacoes do template registram, antes de ir ao
# servidor.
RSpec.describe "Carta de recomendação: validação no navegador", type: :feature, js: true do
  before(:each) do
    letter_template = FactoryBot.create(:form_template, name: "Carta", template_type: "Carta de Recomendação")
    FactoryBot.create(
      :form_field, form_template: letter_template, name: "Recomenda",
      field_type: Admissions::FormField::RADIO,
      configuration: { "required" => true, "values" => ["Sim", "Nao"] }.to_json
    )
    @process = FactoryBot.create(
      :admission_process, simple_url: "carta-cliente-#{SecureRandom.hex(4)}", letter_template: letter_template,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days
    )
    application = FactoryBot.create(:admission_application, admission_process: @process, name: "Candidata")
    @carta = FactoryBot.create(
      :letter_request, admission_application: application, name: "Recomendador",
      filled_form: FactoryBot.create(:filled_form, form_template: letter_template, is_filled: false)
    )
    visit admission_letter_path(admission_id: @process.simple_id, id: @carta.access_token)
  end

  def mensagem_do_radio
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("input[type=radio]"))
        .map(function (i) { return i.validationMessage; }).join("")
    JS
  end

  it "controle: com a resposta marcada, a carta é enviada" do
    choose "Sim"
    find("#submit").click
    expect(page).to have_content(I18n.t("admissions.letters.update.success"))
    expect(@carta.filled_form.reload.is_filled).to be true
  end

  it "sem a resposta obrigatória, o navegador barra o envio antes do servidor" do
    find("#submit").click
    expect(mensagem_do_radio).not_to be_empty
    expect(page).to have_no_css("#errorExplanation")
    expect(@carta.filled_form.reload.is_filled).to be false
  end
end
