# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O "remove" do seletor de cursos no formulário da instituição, com o envio que
# o navegador monta. O que fica no banco está em
# spec/requests/institution_major_removal_spec.rb.
RSpec.describe "Tirar curso da instituição", type: :feature, js: true do
  before(:each) do
    @institution = FactoryBot.create(:institution, name: "Instituição")
    %w[Computação Física].each { |name| FactoryBot.create(:major, name: name, institution: @institution) }
    login_as(create_confirmed_user([FactoryBot.create(:role_secretaria)], "sec.inst@ic.uff.br", "Secretaria"))
  end

  it "mostra a recusa no formulário, que volta com o curso e com o resto do que foi digitado" do
    visit institutions_path
    find("tr.record a.edit").click
    expect(page).to have_css(".record-select-option", count: 2)
    fill_in "Nome", with: "Nome Novo"
    find(".record-select-option", text: "Computação").find("a.remove").click
    expect(page).to have_css(".record-select-option", count: 1)
    click_button "Atualizar"

    expect(page).to have_css(".as_form.update .errorExplanation", text: "Não é possível tirar o curso Computação da instituição")
    expect(page).to have_css(".record-select-option", count: 2)
    expect(page).to have_css(".record-select-option", text: "Computação")
    expect(page).to have_field("Nome", with: "Nome Novo")
    expect(@institution.reload.name).to eq("Instituição")

    click_button "Atualizar"
    expect(page).to have_no_css(".as_form.update")
    expect(@institution.reload.name).to eq("Nome Novo")
    expect(@institution.majors.pluck(:name)).to contain_exactly("Computação", "Física")
  end
end
