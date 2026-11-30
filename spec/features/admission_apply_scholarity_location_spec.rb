# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# Issue #703: o script do local acha os campos do item pelo id dele, e id
# repetido entre dois itens grava num a juncao dos locais dos dois. O id saia
# de um sorteio entre 10000 valores; o stub repete esse sorteio para provar
# que ele deixou de decidir o id.

RSpec.describe "Escolaridade com id de item repetido", type: :feature, js: true do
  before(:each) do
    template = FactoryBot.create(:form_template, name: "Inscricao")
    campo = FactoryBot.create(
      :form_field, form_template: template, name: "Formacao",
      field_type: Admissions::FormField::SCHOLARITY,
      configuration: { values: ["Graduação", "Mestrado"], statuses: ["Completo", "Em andamento"] }.to_json
    )
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "escolaridade-#{SecureRandom.hex(4)}",
      form_template: template, start_date: Date.current - 10.days,
      end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    filled_form = FactoryBot.create(:filled_form, form_template: template, is_filled: true)
    preenchido = FactoryBot.create(:filled_form_field, filled_form: filled_form, form_field: campo, value: nil)
    @graduacao = FactoryBot.create(:filled_form_field_scholarity, filled_form_field: preenchido,
      level: "Graduação", location: "Niteroi, RJ")
    @mestrado = FactoryBot.create(:filled_form_field_scholarity, filled_form_field: preenchido,
      level: "Mestrado", location: "Campinas, SP")
    @application = FactoryBot.create(:admission_application, admission_process: @process, filled_form: filled_form)
  end

  def reenviar_sem_mudar
    visit edit_admission_apply_path(admission_id: @process.simple_id, id: @application.token)
    expect(page).to have_selector(".scholarity-location", count: 2)
    find("input[type=submit]", match: :first).click
    expect(page).to have_no_current_path(/edit/)
  end

  it "grava em cada item o próprio local, mesmo com o sorteio antigo repetido" do
    allow(Random).to receive(:rand).and_call_original
    allow(Random).to receive(:rand).with(10000).and_return(4242)

    reenviar_sem_mudar

    expect(@graduacao.reload.location).to eq "Niteroi, RJ"
    expect(@mestrado.reload.location).to eq "Campinas, SP"
  end

  it "controle: sem sorteio igual, cada item fica com o próprio local" do
    reenviar_sem_mudar

    expect(@graduacao.reload.location).to eq "Niteroi, RJ"
    expect(@mestrado.reload.location).to eq "Campinas, SP"
  end
end
