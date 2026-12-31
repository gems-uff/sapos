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
    enter_application(@inscricao)
    get edit_admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token)
  end

  it "controle: sem troca, a inscrição abre" do
    abrir
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Dado")
  end

  it "rascunho iniciado no template antigo abre no template do processo", pending: "issue #790" do
    @processo.update!(form_template: @novo)
    abrir
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Outro dado")
  end
end
