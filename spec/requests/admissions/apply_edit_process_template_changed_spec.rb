# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #790: inscricao iniciada com um template e processo que depois passa a usar outro:
# a tela de edicao monta os campos pelo template do processo e as respostas
# pelo do formulario preenchido, que nao casam.
RSpec.describe "Inscrição iniciada antes da troca do template do processo", type: :request do
  include AdmissionsScenarioHelpers

  before(:each) do
    @antigo = create_admission_template("Antigo", { "Dado" => Admissions::FormField::STRING })
    @novo = create_admission_template("Novo", { "Outro dado" => Admissions::FormField::STRING })
    @processo = FactoryBot.create(
      :admission_process, simple_url: "troca-template-#{SecureRandom.hex(4)}", form_template: @antigo,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days
    )
    @inscricao = FactoryBot.create(
      :admission_application, admission_process: @processo,
      filled_form: FactoryBot.create(:filled_form, form_template: @antigo, is_filled: false)
    )
  end

  def abrir
    get edit_admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token)
  end

  it "controle: sem troca, a inscrição abre" do
    abrir
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Dado")
  end

  it "rascunho iniciado no template antigo abre no template do processo" do
    @processo.update!(form_template: @novo)
    abrir
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Outro dado")
  end
  it "envio do rascunho migrado grava só as respostas do template novo" do
    @inscricao.filled_form.fields.create!(form_field: @antigo.fields.first, value: "velha")
    @processo.update!(form_template: @novo)
    put admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token),
      params: { record: { filled_form_attributes: {
        id: @inscricao.filled_form.id,
        fields_attributes: { "0" => { form_field_id: @novo.fields.first.id, value: "nova" } }
      } } }
    formulario = @inscricao.filled_form.reload
    expect(formulario.form_template).to eq(@novo)
    expect(formulario.fields.map(&:value)).to eq(["nova"])
  end

  it "inscrição enviada no template antigo abre sem oferecer o formulário novo" do
    @inscricao.filled_form.fields.create!(form_field: @antigo.fields.first, value: "resposta antiga")
    @inscricao.filled_form.update!(is_filled: true)
    @processo.update!(form_template: @novo, edit_date: Date.current + 10.days)
    abrir
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("resposta antiga")
    expect(response.body).not_to include("Outro dado")
  end

  it "tela interna abre o rascunho no template do processo" do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.template@ic.uff.br", "Adm")
    @processo.update!(form_template: @novo, staff_can_edit: true)
    get edit_admission_application_path(@inscricao, override: true)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Outro dado")
  end

  it "quem não edita o formulário principal não migra o rascunho ao salvar" do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.salva@ic.uff.br", "Adm")
    @inscricao.filled_form.fields.create!(form_field: @antigo.fields.first, value: "velha")
    @processo.update!(form_template: @novo)
    put admission_application_path(@inscricao), params: { record: { name: "Outro nome" } }
    formulario = @inscricao.filled_form.reload
    expect(formulario.form_template).to eq(@antigo)
    expect(formulario.fields.map(&:value)).to eq(["velha"])
  end
end
