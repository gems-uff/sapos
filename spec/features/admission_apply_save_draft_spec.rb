# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #604, item 2: o botao "Salvar" grava a inscricao com obrigatorio em
# branco, e o navegador nao o barra (formnovalidate, sem
# runFilledFormValidations). "Enviar inscricao" continua barrado. O que o
# servidor confere no rascunho esta em spec/requests/admissions/apply_draft_spec.rb.
RSpec.describe "Inscrição: botão Salvar (rascunho)", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  before(:each) do
    @template = create_admission_template("Inscricao", {
      "Outros dados" => Admissions::FormField::GROUP,
      "Apelido" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } },
    })
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "rascunho-#{SecureRandom.hex(4)}",
      form_template: @template, require_session: false,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days,
      edit_date: Date.current + 20.days
    )
    visit new_admission_apply_path(admission_id: @process.simple_id)
    expect(aviso_de_saida_armado?).to be true
  end

  def preencher_identificacao
    find("#record_name").set("Ana")
    find("#record_email").set("zzana@example.com")
  end

  def inscricao
    Admissions::AdmissionApplication.find_by(email: "zzana@example.com")
  end

  it "grava o rascunho com o obrigatorio em branco, sem o balao do navegador" do
    preencher_identificacao
    registrar_aviso_na_saida

    find("#save_draft").click

    expect(page).to have_current_path(admissions_path)
    expect(page).to have_content(I18n.t("admissions.apply.update.draft_token_sent", email: "zzana@example.com", end_date: I18n.l(@process.end_date)))
    expect(inscricao.filled_form.is_filled).to be(false)
    expect(inscricao.submission_time).to be_nil
  end

  it "desliga o aviso de saida quando a pagina sai depois do Salvar" do
    preencher_identificacao
    registrar_aviso_na_saida

    find("#save_draft").click

    expect(page).to have_current_path(admissions_path)
    expect(aviso_na_saida).to eq "desligado"
  end

  it "grava com o obrigatorio em branco num grupo recolhido" do
    preencher_identificacao
    within(find("h5", text: "Outros dados")) { click_link "Ocultar" }

    find("#save_draft").click

    expect(page).to have_current_path(admissions_path)
    expect(inscricao).to be_present
  end

  it "o servidor ainda recusa o rascunho sem nome, e a tela volta com o erro" do
    find("#record_email").set("zzana@example.com")

    find("#save_draft").click

    expect(page).to have_css("#errorExplanation")
    expect(inscricao).to be_nil
  end

  # Controle: sem ele, "Salvar passa" valeria tambem se o navegador tivesse
  # parado de barrar qualquer envio.
  it "controle: Enviar inscricao com o mesmo obrigatorio em branco continua barrado" do
    preencher_identificacao

    find("#submit").click

    expect_foco_no_campo("Apelido")
    expect(page).to have_current_path(/apply\/new/)
    expect(inscricao).to be_nil
    expect(aviso_de_saida_armado?).to be true
  end
end
