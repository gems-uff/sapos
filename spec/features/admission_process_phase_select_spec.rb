# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A secretaria monta as fases do edital pelo seletor de fase do formulário
# (issue #816). O que ela não faz nas fases está em
# spec/requests/admissions/admission_phase_select_secretary_spec.rb.
RSpec.describe "Fase do edital pela secretaria", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  before(:each) do
    @phase = FactoryBot.create(:admission_phase, name: "Entrevista")
    template = create_admission_template("Inscricao", { "campo" => Admissions::FormField::STRING })
    @process = create_closed_admission_process(template, simple_url: "fase-secretaria")
    login_as(create_confirmed_user([FactoryBot.create(:role_secretaria)], "sec.fases@ic.uff.br", "Secretaria"))
  end

  it "inclui no edital a fase escolhida no seletor" do
    visit admission_processes_path
    find("tr.record a.edit").click
    find(".phases-sub-form a.as_create_another").click
    field = find(".phases-sub-form tr.association-record-new input.recordselect")
    open_record_select("##{field[:id]}", "admissions_admission_phases").send_keys("Entrevista")
    expect(page).to have_css("#record-select-admissions_admission_phases li.record", count: 1, text: "Entrevista")
    find("#record-select-admissions_admission_phases li.record").click
    click_button "Atualizar"

    expect(page).to have_no_css(".as_form.update")
    expect(@process.reload.phases.map(&:admission_phase)).to eq([@phase])
  end
end
