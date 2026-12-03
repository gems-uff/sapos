# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: o envio barrado abre a area recolhida do campo que reprovou
# (admission_apply_collapsed_validation_spec.rb). Aqui, os tipos de campo que
# reprovam de jeitos diferentes: selecao, numero e arquivo obrigatorios (o
# navegador barra), Checkbox Multiplo abaixo do minimo (a validacao propria
# barra), e-mail malformado num pedido de carta (o navegador barra, na area das
# cartas). E o envio pelo Enter, que passa pelo mesmo caminho do botao. Cada
# caso tem o controle com a area aberta.
RSpec.describe "Admission apply: área recolhida por tipo de campo", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  def abrir_inscricao(campos, attrs = {})
    template = create_admission_template("Inscricao", { "Grupo" => Admissions::FormField::GROUP }.merge(campos))
    process = FactoryBot.create(
      :admission_process, {
        name: "Mestrado", simple_url: "tipos-#{SecureRandom.hex(4)}",
        form_template: template, start_date: Date.current - 10.days,
        end_date: Date.current + 10.days, edit_date: Date.current + 20.days
      }.merge(attrs)
    )
    visit new_admission_apply_path(admission_id: process.simple_id)
    find("#record_name").set("Ana")
    find("#record_email").set("ana@example.com")
  end

  def recolher(grupo)
    within(find("h5", text: grupo)) { click_link "Ocultar" }
  end

  context "com uma seleção obrigatória" do
    before(:each) do
      abrir_inscricao("Nivel" => {
        field_type: Admissions::FormField::SELECT,
        configuration: { "required" => true, "values" => ["A", "B"], "default_check" => true, "default" => "" }
      })
    end

    it "controle: com o grupo aberto, o envio para na seleção" do
      find("#submit").click
      expect_foco_no_campo("Nivel")
    end

    it "com o grupo recolhido, o envio abre o grupo e para na seleção" do
      recolher("Grupo")
      find("#submit").click
      expect_foco_no_campo("Nivel")
      expect(page).to have_current_path(/apply\/new/)
    end
  end

  context "com um número obrigatório" do
    before(:each) do
      abrir_inscricao("Nota" => { field_type: Admissions::FormField::NUMBER, configuration: { "required" => true } })
    end

    it "controle: com o grupo aberto, o envio para no número" do
      find("#submit").click
      expect_foco_no_campo("Nota")
    end

    it "com o grupo recolhido, o envio abre o grupo e para no número" do
      recolher("Grupo")
      find("#submit").click
      expect_foco_no_campo("Nota")
    end
  end

  context "com um Checkbox Múltiplo abaixo do mínimo" do
    before(:each) do
      abrir_inscricao("Areas" => {
        field_type: Admissions::FormField::COLLECTION_CHECKBOX,
        configuration: { "values" => ["A", "B", "C"], "minselection" => 2, "maxselection" => 3 }
      })
      check "A"
    end

    it "controle: com o grupo aberto, o envio para nas caixas" do
      find("#submit").click
      expect_foco_em("input[type=checkbox]")
    end

    it "com o grupo recolhido, o envio abre o grupo e para nas caixas" do
      recolher("Grupo")
      find("#submit").click
      expect(page).to have_field("A", type: "checkbox", visible: true)
      expect_foco_em("input[type=checkbox]")
    end
  end

  context "com um arquivo obrigatório" do
    before(:each) do
      abrir_inscricao("Comprovante" => { field_type: Admissions::FormField::FILE, configuration: { "required" => true } })
    end

    it "controle: com o grupo aberto, o envio para no arquivo" do
      find("#submit").click
      expect_foco_em("input[type=file]")
    end

    it "com o grupo recolhido, o envio abre o grupo e para no arquivo" do
      recolher("Grupo")
      find("#submit").click
      expect_foco_em("input[type=file]")
    end
  end

  context "com um pedido de carta acrescentado e o e-mail malformado" do
    before(:each) do
      letter_template = FactoryBot.create(
        :form_template, name: "Carta", template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
      )
      abrir_inscricao({ "Apelido" => Admissions::FormField::STRING },
        { letter_template:, min_letters: 0, max_letters: 3 })
      click_link I18n.t("admissions.apply.edit.letter.add")
      find(".letter_request input[type=email]").set("nao-e-email")
      find(".letter_request input[name$='[name]']").set("Fulano")
    end

    it "controle: com as cartas abertas, o envio para no e-mail" do
      find("#submit").click
      expect_foco_em(".letter_request input[type=email]")
    end

    it "com as cartas recolhidas, o envio abre a área e para no e-mail" do
      recolher(I18n.t("admissions.apply.edit.letters"))
      find("#submit").click
      expect_foco_em(".letter_request input[type=email]")
    end
  end

  context "com um obrigatório comum no grupo, enviado pelo Enter" do
    before(:each) do
      abrir_inscricao("Apelido" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } })
      recolher("Grupo")
    end

    it "controle: pelo botão, o envio abre o grupo" do
      find("#submit").click
      expect_foco_no_campo("Apelido")
    end

    it "pelo Enter no nome, o envio abre o grupo e o aviso de saída continua armado" do
      find("#record_name").send_keys(:enter)
      expect_foco_no_campo("Apelido")
      expect(aviso_de_saida_armado?).to be true
    end
  end
end
