# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #604: os pedidos de carta saem so no "Enviar inscricao", nunca no
# "Salvar" (decisao do mantenedor), e a tela diz isso.
RSpec.describe "Rascunho da inscricao: pedidos de carta", type: :request do
  include AdmissionsScenarioHelpers

  before(:each) do
    @template = create_admission_template("Inscricao", {
      "Dado" => { field_type: Admissions::FormField::STRING, configuration: { required: true } },
    })
    @campo = @template.fields.find_by!(name: "Dado")
    carta = create_admission_template("Carta", { "Parecer" => Admissions::FormField::STRING },
      template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER)
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "rascunho-cartas", form_template: @template,
      letter_template: carta, min_letters: nil, max_letters: 2, require_session: false,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days,
      edit_date: Date.current + 20.days
    )
    ActionMailer::Base.deliveries.clear
  end

  after(:each) { ActionMailer::Base.deliveries.clear }

  def criar(dado, rascunho:)
    params = { record: {
      name: "ZZ Pessoa", email: "zzcartas@example.com",
      filled_form_attributes: {
        enable_submission: "1",
        fields_attributes: { "0" => { form_field_id: @campo.id, value: dado } },
      },
      letter_requests_attributes: {
        "0" => { name: "ZZ Recomendador", email: "zzrecomenda@example.com", telephone: "" },
      },
    } }
    params[:save_draft] = "1" if rascunho
    post admission_apply_index_path(admission_id: @process.simple_id), params: params
  end

  def destinatarios
    ActionMailer::Base.deliveries.flat_map(&:to)
  end

  it "Salvar grava o pedido de carta e nao escreve ao recomendador" do
    criar("", rascunho: true)

    expect(response).to have_http_status(:redirect)
    application = Admissions::AdmissionApplication.find_by!(email: "zzcartas@example.com")
    expect(application.letter_requests.count).to eq(1)
    expect(destinatarios).to eq(["zzcartas@example.com"])
  end

  it "controle: Enviar inscricao escreve ao recomendador" do
    criar("preenchido", rascunho: false)

    expect(destinatarios).to include("zzrecomenda@example.com")
  end

  it "a tela avisa que os pedidos saem quando a inscricao for enviada" do
    get new_admission_apply_path(admission_id: @process.simple_id)

    expect(response.body).to include(I18n.t("admissions.apply.edit.letter.sent_on_submit"))
  end
end
