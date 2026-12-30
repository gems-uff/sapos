# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O seletor de modo da condição de formulário tem "Nenhuma" porque é o mesmo nos
# formulários de comitê, fase, seletor e configuração de ranking e configuração
# de relatório, onde ela tira a condição do registro. Na tela própria da
# condição, que o link da lista abre, não há registro de onde tirá-la: o envio
# vai sem os campos do formulário e é recusado, sem dizer por quê.
RSpec.describe "Modo Nenhuma da condição de formulário", type: :feature, js: true do
  before(:each) do
    FactoryBot.create(:form_field, name: "linha")
    @condition = FactoryBot.create(:form_condition, mode: Admissions::FormCondition::CONDITION,
      field: "linha", condition: Admissions::FormCondition::EQUALS, value: "Redes")
    @committee = FactoryBot.create(:admission_committee, name: "Comitê", form_condition: @condition)
    @without_condition = FactoryBot.create(:admission_committee, name: "Outro")
    login_as(create_confirmed_user([FactoryBot.create(:role_coordenacao)], "coord.condicao@ic.uff.br", "Coord"))
  end

  let(:nenhuma) { Admissions::FormCondition::NONE }
  let(:modos) { [Admissions::FormCondition::CONDITION, Admissions::FormCondition::AND, Admissions::FormCondition::OR] }

  # A tela própria da condição, aberta pela célula da lista de comitês.
  def open_own_screen(link)
    visit admission_committees_path
    within("td.form_condition-column", text: link) { click_link link }
    find(".form-condition-widget > .mode > select")
  end

  def offered_modes(select)
    select.all("option").map(&:text)
  end

  it "o formulário do comitê oferece Nenhuma, que tira a condição do comitê (controle)" do
    visit edit_admission_committee_path(@committee)
    select = find(".form-condition-widget > .mode > select")
    expect(offered_modes(select)).to eq([nenhuma, *modos])
    select.select(nenhuma)
    click_button "Atualizar"

    expect(page).to have_no_css(".form-condition-widget")
    expect(@committee.reload.form_condition).to be_nil
  end

  it "a tela própria grava a mudança da condição (controle)" do
    open_own_screen("linha = Redes")
    find(".form-condition-widget .value-input").set("Banco")
    click_button "Atualizar"

    expect(page).to have_css("td.form_condition-column", text: "linha = Banco")
    expect(@condition.reload.value).to eq("Banco")
  end

  it "a edição na tela própria não oferece Nenhuma", pending: "issue #843" do
    expect(offered_modes(open_own_screen("linha = Redes"))).to eq(modos)
  end

  it "a criação na tela própria não oferece Nenhuma", pending: "issue #843" do
    expect(offered_modes(open_own_screen("Criar Novo"))).to eq(modos)
  end
end
