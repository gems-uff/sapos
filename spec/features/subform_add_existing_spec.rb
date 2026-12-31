# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# O rodapé do subformulário não oferece a linha que está no banco sem dono
# (chave do pai nula): só acrescenta linha nova. Todos os cadastros estão em
# spec/requests/subform_add_existing_spec.rb; aqui, o que o navegador mostra.
RSpec.describe "Adicionar linha no subformulário", type: :feature, js: true do
  let!(:role_adm) { FactoryBot.create(:role_administrador) }
  let!(:user) { create_confirmed_user([role_adm]) }
  let!(:level) { FactoryBot.create(:level, name: "Doutorado") }
  let!(:phase) { FactoryBot.create(:phase, name: "Pedido de Banca") }
  let(:subform) { "#as_phases-#{phase.id}-phase_durations-subform" }

  # O modelo exige o dono, então a linha sem ele se grava sem validação.
  before(:each) do
    FactoryBot.create(:phase_duration, phase: phase, level: level).update_columns(phase_id: nil)
    login_as(user)
    visit "/phases"
    find("#as_phases-edit-#{phase.id}-link").click
    wait_for_ajax
  end

  it "insere uma linha nova em branco e não oferece a que está sem dono" do
    rows = page.all("#{subform} .sub-form-record").size
    within(subform) do
      expect(page).to have_no_css("select[name=associated_id]")
      expect(page).to have_no_text("Adicionar Existente")
      find("a.as_create_another").click
    end
    expect(page).to have_css("#{subform} .sub-form-record", count: rows + 1)
  end
end
