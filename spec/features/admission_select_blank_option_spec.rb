# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O que o navegador mostra e manda da lista do campo Seleção (#855): ela abre
# na opção em branco, que só o campo não obrigatório aceita como resposta.
RSpec.describe "Inscrição: opção em branco do campo Seleção", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  def inscricao_com(configuracao, resposta = nil)
    template = create_admission_template(
      "Inscricao", { "Regime" => { field_type: Admissions::FormField::SELECT, configuration: configuracao.merge("values" => %w[Integral Parcial]) } }
    )
    processo = create_closed_admission_process(
      template, simple_url: "selecao-#{SecureRandom.hex(4)}", end_date: Date.current + 5.days, edit_date: Date.current + 5.days
    )
    @inscricao = create_application(processo, filled: !resposta.nil?, fields: resposta ? { "Regime" => resposta } : {})
    visit_application_edit(@inscricao)
  end

  def enviar
    find("#submit").click
  end

  def respostas_gravadas
    @inscricao.filled_form.fields.reload.map(&:value)
  end

  it "não obrigatório: abre em branco e, sem mexer, grava em branco" do
    inscricao_com({})

    expect(page).to have_select("Regime", options: ["", "Integral", "Parcial"], selected: "")
    enviar
    expect(page).to have_no_css("#submit")
    expect(respostas_gravadas).to eq([""])
  end

  it "não obrigatório: a resposta em branco já gravada abre em branco e assim fica" do
    inscricao_com({}, "")

    expect(page).to have_select("Regime", selected: "")
    enviar
    expect(page).to have_no_css("#submit")
    expect(respostas_gravadas).to eq([""])
  end

  it "não obrigatório: quem já respondeu pode voltar ao branco" do
    inscricao_com({}, "Parcial")

    expect(page).to have_select("Regime", selected: "Parcial")
    find_field("Regime").find("option[value='']").select_option
    enviar
    expect(page).to have_no_css("#submit")
    expect(respostas_gravadas).to eq([""])
  end

  it "obrigatório: abre em branco, o navegador barra o envio sem escolha e aceita com ela" do
    inscricao_com({ "required" => true })

    expect(page).to have_select("Regime", options: ["", "Integral", "Parcial"], selected: "")
    enviar
    expect_foco_no_campo("Regime")
    expect(respostas_gravadas).to eq([])

    select "Parcial", from: "Regime"
    enviar
    expect(page).to have_no_css("#submit")
    expect(respostas_gravadas).to eq(["Parcial"])
  end
end
