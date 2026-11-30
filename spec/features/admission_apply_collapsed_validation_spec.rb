# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: campo reprovado pela validacao do navegador dentro de uma area
# recolhida (grupo do formulario, fase anterior, ranking) nao consegue mostrar
# a mensagem, e o envio parava sem dizer por que. A area abre e a mensagem
# aparece.
RSpec.describe "Admission apply: validação em área recolhida", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  before(:each) do
    template = create_admission_template("Inscricao", {
      "Outros dados" => Admissions::FormField::GROUP,
      "Apelido" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } },
      "Dados complementares" => Admissions::FormField::GROUP,
      "Bolsa" => {
        field_type: Admissions::FormField::RADIO,
        configuration: { "required" => true, "values" => ["Sim", "Nao"] }
      },
    })
    process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "recolhida-#{SecureRandom.hex(4)}",
      form_template: template, start_date: Date.current - 10.days,
      end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    visit new_admission_apply_path(admission_id: process.simple_id)
  end

  def recolher(grupo)
    within(find("h5", text: grupo)) { click_link "Ocultar" }
  end

  def mensagem_da_bolsa
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("input[type=radio]"))
        .map(function (i) { return i.validationMessage; }).join("")
    JS
  end

  it "controle: com o grupo aberto, o envio para na Bolsa em branco" do
    fill_in "Apelido", with: "Ana"
    find("#submit").click
    expect(mensagem_da_bolsa).not_to be_empty
    expect(page).to have_field("Sim", type: "radio", visible: true)
  end

  it "com o grupo recolhido, o envio abre o grupo e mostra a Bolsa em branco" do
    fill_in "Apelido", with: "Ana"
    recolher("Dados complementares")
    expect(page).to have_no_field("Sim", type: "radio", visible: true)
    find("#submit").click
    expect(mensagem_da_bolsa).not_to be_empty
    expect(page).to have_field("Sim", type: "radio", visible: true)
  end

  # O campo obrigatorio comum nao tem validacao propria: quem barra o envio e
  # o navegador, que tambem nao mostra mensagem em campo escondido.
  it "com a Bolsa respondida e o grupo do Apelido recolhido, o envio abre o grupo do Apelido" do
    # Nome e e-mail, no topo e visiveis, viriam antes na ordem da pagina.
    find("#record_name").set("Ana")
    find("#record_email").set("ana@example.com")
    choose "Sim"
    recolher("Outros dados")
    expect(page).to have_no_field("Apelido", visible: true)
    find("#submit").click
    expect(page).to have_field("Apelido", visible: true)
  end

  it "com o nome em branco no topo, o envio não abre o grupo recolhido" do
    choose "Sim"
    recolher("Outros dados")
    find("#submit").click
    expect(page).to have_no_field("Apelido", visible: true)
  end

  # O grupo que abre e o do campo que reprovou, nao o do primeiro campo
  # invalido escondido da pagina.
  it "com os dois grupos recolhidos e a Bolsa em branco, o envio abre o grupo da Bolsa" do
    recolher("Dados complementares")
    recolher("Outros dados")
    find("#submit").click
    expect(page).to have_field("Sim", type: "radio", visible: true)
    expect(mensagem_da_bolsa).not_to be_empty
  end
end
