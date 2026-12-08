# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: os specs do envio barrado provam a mensagem do navegador pelo
# foco no campo (expect_foco_no_campo, em filled_form_validation_helpers.rb).
# Este guarda essa prova: expect_foco_no_campo nao pode dar verde quando
# nenhuma mensagem sai. Aqui o reportValidity e trocado por um que nao mostra
# nada nem foca. Se o clique no botao nao tirasse o foco do campo digitado por
# ultimo, o foco continuaria nele e a prova passaria sem mensagem nenhuma.
RSpec.describe "Admission apply: o foco no campo prova a mensagem", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  before(:each) do
    template = create_admission_template("Inscricao", { "Inicio" => Admissions::FormField::DATE })
    process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "foco-#{SecureRandom.hex(4)}",
      form_template: template, start_date: Date.current - 10.days,
      end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    visit new_admission_apply_path(admission_id: process.simple_id)
    find("#record_name").set("Ana")
    find("#record_email").set("ana@example.com")
    page.execute_script(<<~JS)
      HTMLInputElement.prototype.reportValidity = function () { return this.validity.valid; };
    JS
  end

  def digitar_data(valor)
    campo = find_field("Inicio")
    campo.set(valor)
    campo.send_keys(:escape)
  end

  it "controle: com o foco fora do campo antes do clique, o foco não vai para ele" do
    digitar_data("99/99/9999")
    find("#record_name").click
    find("#submit").click
    expect(page).to have_current_path(/apply\/new/)
    expect { expect_foco_no_campo("Inicio") }.to raise_error(Capybara::ExpectationNotMet)
  end

  it "com o foco no campo antes do clique, a prova não passa sem mensagem" do
    digitar_data("99/99/9999")
    find("#submit").click
    expect(page).to have_current_path(/apply\/new/)
    expect { expect_foco_no_campo("Inicio") }.to raise_error(Capybara::ExpectationNotMet)
  end
end
