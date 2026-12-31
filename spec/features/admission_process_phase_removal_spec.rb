# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O "Remover" da fase no formulário do edital, com o envio que o navegador
# monta. As recusas e o que fica no banco estão em
# spec/requests/admissions/admission_process_phase_removal_spec.rb.
RSpec.describe "Remover fase do edital", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  before(:each) do
    template = create_admission_template("Inscricao", { "campo" => Admissions::FormField::STRING })
    @process = create_closed_admission_process(template, simple_url: "remove-fase")
    @interview, @exam = ["Entrevista", "Prova"].map do |name|
      phase = FactoryBot.create(:admission_phase, name: name)
      FactoryBot.create(:admission_process_phase, admission_process: @process, admission_phase: phase)
    end
    login_as(create_confirmed_user([FactoryBot.create(:role_secretaria)], "sec.remove@ic.uff.br", "Secretaria"))
  end

  it "apaga a fase removida, e o formulário do edital volta a abrir sem ela" do
    visit admission_processes_path
    find("tr.record a.edit").click
    expect(page).to have_css(".phases-sub-form tr.association-record", count: 2)
    row = find(".phases-sub-form input[type=hidden][value='#{@interview.id}'][name$='[id]']", visible: :all)
      .ancestor("tr.association-record")
    row.find("a.destroy").click
    expect(page).to have_css(".phases-sub-form tr.association-record", count: 1)
    click_button "Atualizar"

    expect(page).to have_no_css(".as_form.update")
    expect(Admissions::AdmissionProcessPhase.pluck(:id)).to eq([@exam.id])

    find("tr.record a.edit").click
    expect(page).to have_css(".phases-sub-form tr.association-record", count: 1)
  end
end
