# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #755, pela edicao da equipe: trocar o e-mail do recomendador gera
# codigo novo e manda o pedido ao endereco novo. A falha da entrega nao pode
# deixar a carta marcada como enviada, senao o reenvio do formulario do
# candidato nao a manda de novo. A falha se monta como em
# delivery_failure_spec.rb.
RSpec.describe "Falha de entrega na troca do recomendador pela equipe", type: :request do
  before(:each) do
    @falhar_para = []
    allow_any_instance_of(Mail::TestMailer).to receive(:deliver!).and_wrap_original do |original, mail|
      raise Errno::EPIPE, "sendmail" if Array(mail.to).intersect?(@falhar_para)
      original.call(mail)
    end
    allow(ExceptionNotifier).to receive(:notify_exception)

    @template = create_admission_template(
      "Entrega", { "Dado" => Admissions::FormField::STRING, "Correio" => Admissions::FormField::STRING }
    )
    @template.fields.find_by!(name: "Correio").update!(sync: Admissions::FormField::SYNC_EMAIL)
    carta = create_admission_template("Carta Entrega", { "Parecer" => Admissions::FormField::STRING },
      template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER)
    @processo = FactoryBot.create(
      :admission_process, name: "Entrega", simple_url: "falha-equipe-#{SecureRandom.hex(4)}",
      form_template: @template, letter_template: carta, min_letters: nil, max_letters: 2,
      require_session: false, staff_can_edit: true,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    post admission_apply_index_path(admission_id: @processo.simple_id), params: { record: {
      name: "Pessoa", letter_requests_attributes: { "0" => { name: "Rec", email: "rec@example.com" } },
      filled_form_attributes: { enable_submission: "1", fields_attributes: campos(nil, "pessoa@example.com") },
    } }
    @inscricao = Admissions::AdmissionApplication.find_by!(email: "pessoa@example.com")
    @pedido = @inscricao.letter_requests.first
    ActionMailer::Base.deliveries.clear
  end

  after(:each) do
    ActionMailer::Base.deliveries.clear
  end

  def enviados
    ActionMailer::Base.deliveries.flat_map(&:to)
  end

  def campos(inscricao, correio)
    @template.fields.order(:id).each_with_index.to_h do |campo, i|
      entrada = { form_field_id: campo.id, value: campo.name == "Correio" ? correio : "dado" }
      existente = inscricao&.filled_form&.fields&.find_by(form_field_id: campo.id)
      entrada[:id] = existente.id if existente
      [i.to_s, entrada]
    end
  end

  # O que a edicao total envia para o pedido de carta.
  def equipe_troca_email(novo)
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)])
    put admission_application_path(@inscricao), xhr: true, params: {
      can_edit_override: "1",
      record: { letter_requests_attributes: { "0" => {
        id: @pedido.id, name: @pedido.name, email: novo, telephone: ""
      } } },
    }
    expect(response).to have_http_status(:ok)
  end

  def candidato_reenvia
    put admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.reload.token), params: { record: {
      filled_form_attributes: { id: @inscricao.filled_form.id, enable_submission: "1",
                                fields_attributes: campos(@inscricao, "pessoa@example.com") },
    } }
  end

  it "controle: sem falha, o endereco novo recebe o pedido e a carta fica marcada" do
    equipe_troca_email("novo@example.com")
    expect(enviados).to include("novo@example.com")
    expect(@pedido.reload.sent_email).to eq("novo@example.com")
  end

  it "carta cuja mensagem nao saiu segue no proximo envio do candidato", pending: "issue #755" do
    @falhar_para = ["novo@example.com"]
    equipe_troca_email("novo@example.com")
    expect(enviados).not_to include("novo@example.com")

    @falhar_para = []
    ActionMailer::Base.deliveries.clear
    candidato_reenvia
    expect(enviados).to include("novo@example.com")
  end
end
