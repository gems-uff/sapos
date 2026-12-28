# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A secretaria troca os membros do comitê pela linha "Adicionar usuário", que
# abre o seletor de usuário (issue #777). O que ela não faz no comitê, nem em
# Usuários, está em spec/requests/admissions/secretary_committee_spec.rb.
RSpec.describe "Membros do comitê pela secretaria", type: :feature, js: true do
  before(:each) do
    @member = create_confirmed_user([], "membro.atual@ic.uff.br", "Membro Atual")
    @other = create_confirmed_user([], "membro.novo@ic.uff.br", "Membro Novo")
    @committee = FactoryBot.create(:admission_committee, name: "Comitê")
    FactoryBot.create(:admission_committee_member, admission_committee: @committee, user: @member)
    login_as(create_confirmed_user([FactoryBot.create(:role_secretaria)], "sec.membros@ic.uff.br", "Secretaria"))
  end

  it "inclui o usuário escolhido no seletor" do
    visit admission_committees_path
    expect(page).to have_no_link("Adicionar")
    find("tr.record a.edit").click
    click_link I18n.t("active_scaffold.admissions/admission_committee.add_member")
    field = find("tr.association-record-new input.recordselect")
    open_record_select("##{field[:id]}", "users").send_keys("Membro Novo")
    expect(page).to have_css("#record-select-users li.record", count: 1, text: "Membro Novo")
    find("#record-select-users li.record").click
    click_button "Atualizar"

    expect(page).to have_no_css(".as_form.update")
    expect(@committee.reload.users).to contain_exactly(@member, @other)
  end
end
