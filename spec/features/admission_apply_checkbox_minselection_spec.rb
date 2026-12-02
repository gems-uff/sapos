# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Checkbox Multiplo com minimo (issue #605): o navegador barra o envio abaixo
# do minimo, haja maximo configurado ou nao.
RSpec.describe "Admission apply: mínimo do Checkbox Múltiplo no navegador", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  def abrir_com(config)
    template = create_admission_template("Inscricao", {
      "Areas" => {
        field_type: Admissions::FormField::COLLECTION_CHECKBOX,
        configuration: { "values" => ["A", "B", "C"], "minselection" => 2 }.merge(config)
      }
    })
    process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "minimo-#{SecureRandom.hex(4)}",
      form_template: template, start_date: Date.current - 10.days,
      end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    visit new_admission_apply_path(admission_id: process.simple_id)
  end

  def validacoes_aprovam
    page.evaluate_script(<<~JS)
      Object.values(window.customFormValidations).flat().every(function (v) { return v(); })
    JS
  end

  it "controle: com máximo, uma opção marcada não passa e duas passam" do
    abrir_com("maxselection" => 3)
    check "A"
    expect(validacoes_aprovam).to be false
    check "B"
    expect(validacoes_aprovam).to be true
  end

  it "sem máximo, uma opção marcada não passa e duas passam" do
    abrir_com({})
    check "A"
    expect(validacoes_aprovam).to be false
    check "B"
    expect(validacoes_aprovam).to be true
  end

  def mensagem_da_caixa
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("input[type=checkbox]"))
        .map(function (i) { return i.validationMessage; }).join("")
    JS
  end

  it "sem máximo, marcar a segunda opção limpa a mensagem do mínimo" do
    abrir_com({})
    check "A"
    validacoes_aprovam
    expect(mensagem_da_caixa).not_to be_empty
    check "B"
    expect(mensagem_da_caixa).to be_empty
  end

  # O clique no botao, e nao a chamada direta, e o caminho do candidato.
  it "sem máximo, o botão de enviar confere o mínimo" do
    abrir_com({})
    check "A"
    find("#submit").click
    expect(page).to have_current_path(/apply\/new/)
    expect(mensagem_da_caixa).not_to be_empty
  end
end
