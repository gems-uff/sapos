# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: campo reprovado pela validacao do navegador dentro de uma area
# recolhida (grupo do formulario, fase anterior, ranking) nao consegue mostrar
# a mensagem, e o envio parava sem dizer por que. A area abre e a mensagem
# aparece.
#
# A mensagem e o balao do navegador, fora do DOM: quando ele aparece, o foco
# vai para o campo (FilledFormValidationHelpers). Por isso os exemplos cobram o
# foco, alem da area aberta.
RSpec.describe "Admission apply: validação em área recolhida", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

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
    expect_foco_em("input[type=radio]")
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
    expect_foco_no_campo("Apelido")
  end

  it "com o nome em branco no topo, o envio não abre o grupo recolhido" do
    choose "Sim"
    recolher("Outros dados")
    find("#submit").click
    expect(page).to have_no_field("Apelido", visible: true)
    expect_foco_em("#record_name")
  end

  # O grupo que abre e o do campo que reprovou, nao o do primeiro campo
  # invalido escondido da pagina.
  it "com os dois grupos recolhidos e a Bolsa em branco, o envio abre o grupo da Bolsa" do
    recolher("Dados complementares")
    recolher("Outros dados")
    find("#submit").click
    expect(page).to have_field("Sim", type: "radio", visible: true)
    expect(mensagem_da_bolsa).not_to be_empty
    expect_foco_em("input[type=radio]")
  end

  # A validacao propria roda antes da do navegador: com os dois grupos
  # recolhidos, o primeiro envio abre o da Bolsa, mesmo com o Apelido em branco
  # antes dela. Respondida a Bolsa, o envio seguinte abre o grupo do Apelido.
  it "respondida a Bolsa, o envio seguinte abre o grupo do Apelido" do
    find("#record_name").set("Ana")
    find("#record_email").set("ana@example.com")
    recolher("Dados complementares")
    recolher("Outros dados")
    find("#submit").click
    expect(page).to have_field("Sim", type: "radio", visible: true)
    expect(page).to have_no_field("Apelido", visible: true)

    choose "Sim"
    recolher("Dados complementares")
    find("#submit").click
    expect(page).to have_field("Apelido", visible: true)
    expect_foco_no_campo("Apelido")
    expect(page).to have_no_field("Sim", type: "radio", visible: true)
  end
end

# Issue #605: so a validacao do navegador (required de campo comum), com
# campos em branco em dois grupos recolhidos. O navegador mostra a mensagem no
# primeiro na ordem da pagina; so o grupo dele abre.
RSpec.describe "Admission apply: dois grupos recolhidos com obrigatório comum", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  before(:each) do
    template = create_admission_template("Inscricao", {
      "Primeiro grupo" => Admissions::FormField::GROUP,
      "Apelido" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } },
      "Segundo grupo" => Admissions::FormField::GROUP,
      "Cidade natal" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } },
    })
    process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "dois-grupos-#{SecureRandom.hex(4)}",
      form_template: template, start_date: Date.current - 10.days,
      end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    visit new_admission_apply_path(admission_id: process.simple_id)
    find("#record_name").set("Ana")
    find("#record_email").set("ana@example.com")
  end

  def recolher(grupo)
    within(find("h5", text: grupo)) { click_link "Ocultar" }
  end

  it "controle: com os grupos abertos, o envio para no Apelido" do
    find("#submit").click
    expect_foco_no_campo("Apelido")
    expect(page).to have_current_path(/apply\/new/)
  end

  it "com os dois recolhidos, o envio abre só o grupo do Apelido" do
    recolher("Segundo grupo")
    recolher("Primeiro grupo")
    find("#submit").click
    expect(page).to have_field("Apelido", visible: true)
    expect_foco_no_campo("Apelido")
    expect(page).to have_no_field("Cidade natal", visible: true)
    within(find("h5", text: "Segundo grupo")) { expect(page).to have_link("Mostrar") }
  end

  # O primeiro campo invalido da pagina pode estar escondido por outra coisa
  # alem da area recolhida: aberta a area, ele continua sem mostrar a mensagem.
  # A area volta a ficar recolhida, e o campo invalido seguinte tem a vez.
  context "com o Apelido preenchido e os dois grupos recolhidos" do
    before(:each) do
      fill_in "Apelido", with: "Aninha"
    end

    def injetar_campo_escondido_no_primeiro_grupo
      page.execute_script(<<~JS)
        var corpo = Array.from(document.querySelectorAll("h5"))
          .find(function (h) { return h.textContent.indexOf("Primeiro grupo") >= 0; })
          .nextElementSibling;
        var item = document.createElement("li");
        item.innerHTML = '<div style="display:none"><input name="issue605_escondido" required></div>';
        corpo.appendChild(item);
      JS
    end

    def recolher_os_dois_e_enviar
      recolher("Segundo grupo")
      recolher("Primeiro grupo")
      find("#submit").click
    end

    it "controle: o envio abre o grupo da Cidade natal" do
      recolher_os_dois_e_enviar
      expect(page).to have_field("Cidade natal", visible: true)
      expect_foco_no_campo("Cidade natal")
      within(find("h5", text: "Primeiro grupo")) { expect(page).to have_link("Mostrar") }
    end

    it "com um campo escondido por outra coisa no primeiro grupo, ele volta a recolher e o segundo abre" do
      injetar_campo_escondido_no_primeiro_grupo
      recolher_os_dois_e_enviar
      expect(page).to have_field("Cidade natal", visible: true)
      expect_foco_no_campo("Cidade natal")
      expect(page).to have_no_field("Apelido", visible: true)
      within(find("h5", text: "Primeiro grupo")) { expect(page).to have_link("Mostrar") }
    end
  end
end
