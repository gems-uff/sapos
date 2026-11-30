# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: o envio barrado abre a area recolhida do campo que reprovou
# (admission_apply_collapsed_validation_spec.rb). Aqui, o que ele nao pode
# fazer: abrir outra coisa que esteja escondida, ou abrir a area de um campo
# que reprovou num envio anterior; e o aviso de saida da pagina tem de voltar
# depois do envio barrado.
RSpec.describe "Admission apply: o que o envio barrado não abre", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  def processo_com(template)
    process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "barrado-#{SecureRandom.hex(4)}",
      form_template: template, start_date: Date.current - 10.days,
      end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    yield process if block_given?
    process
  end

  def recolher(grupo)
    within(find("h5", text: grupo)) { click_link "Ocultar" }
  end

  context "com uma data e uma bolsa em grupos diferentes" do
    before(:each) do
      template = create_admission_template("Inscricao", {
        "Grupo da data" => Admissions::FormField::GROUP,
        "Inicio" => Admissions::FormField::DATE,
        "Grupo da bolsa" => Admissions::FormField::GROUP,
        "Bolsa" => {
          field_type: Admissions::FormField::RADIO,
          configuration: { "required" => true, "values" => ["Sim", "Nao"] }
        },
      })
      visit new_admission_apply_path(admission_id: processo_com(template).simple_id)
    end

    it "controle: com a bolsa em branco, o envio para nela" do
      find("#submit").click
      expect(page).to have_field("Sim", type: "radio", visible: true)
    end

    # A mensagem que a validacao da bolsa deixou no primeiro envio continua no
    # campo depois de respondida, porque o envio seguinte para antes dela.
    it "a bolsa respondida não reabre o grupo dela quando a data reprova" do
      find("#submit").click
      choose "Sim"
      recolher("Grupo da bolsa")
      fill_in "Inicio", with: "99/99/9999"
      find("#submit").click
      expect(page).to have_no_field("Sim", type: "radio", visible: true)
    end

    it "o aviso de saída da página volta depois do envio barrado" do
      expect(page.evaluate_script("window.onbeforeunload !== null")).to be true
      find("#submit").click
      expect(page.evaluate_script("window.onbeforeunload !== null")).to be true
    end
  end

  context "com uma formação gravada e removida na tela" do
    before(:each) do
      template = FactoryBot.create(:form_template, name: "Inscricao")
      campo = FactoryBot.create(
        :form_field, form_template: template, name: "Formacao",
        field_type: Admissions::FormField::SCHOLARITY,
        configuration: {
          values: ["Graduação"], statuses: ["Completo"], scholarity_institution_required: true
        }.to_json
      )
      process = processo_com(template)
      filled_form = FactoryBot.create(:filled_form, form_template: template, is_filled: true)
      preenchido = FactoryBot.create(:filled_form_field, filled_form: filled_form, form_field: campo, value: nil)
      # Gravada antes de a instituicao passar a ser obrigatoria.
      FactoryBot.create(:filled_form_field_scholarity, filled_form_field: preenchido,
        level: "Graduação", institution: "", location: "Niteroi, RJ")
      application = FactoryBot.create(:admission_application, admission_process: process, filled_form: filled_form)
      visit edit_admission_apply_path(admission_id: process.simple_id, id: application.token)
    end

    it "controle: a formação removida some da tela" do
      click_link "Remover formação"
      expect(page).to have_no_css(".scholarity", visible: true)
    end

    it "a formação removida não reaparece no envio" do
      click_link "Remover formação"
      find("#submit").click
      expect(page).to have_no_css(".scholarity", visible: true)
    end
  end
end
