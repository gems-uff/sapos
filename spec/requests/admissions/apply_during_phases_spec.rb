# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O que o candidato altera pela página da inscrição depois que ela entra nas
# fases: o formulário de inscrição, com as cartas, na fase que o deixa editar e
# no prazo do edital. O envio que traz o formulário fechado é recusado, com o
# motivo. A regra da comissão, na edição interna, está em
# admission_application_phase_forms_spec.rb.
RSpec.describe "Formulário de inscrição na página do candidato, durante as fases", type: :request do
  before(:each) do
    allow(Notifier).to receive(:send_emails)

    inscricao = create_admission_template("Inscricao", { "Dado" => Admissions::FormField::STRING })
    @processo = create_closed_admission_process(
      inscricao, simple_url: "fases-do-candidato", edit_date: Date.current + 5.days
    )
    ficha = create_admission_template("Ficha", { "Resumo" => Admissions::FormField::STRING })
    @primeira, @segunda = [1, 2].map { |ordem| add_phase(@processo, ordem, shared_form: ficha, candidate_can_edit: true) }
    @inscricao = create_application(
      @processo, name: "Candidata", fields: { "Dado" => "de antes" }, admission_phase: @segunda
    )
    create_phase_result(@inscricao, @primeira, Admissions::AdmissionPhaseResult::SHARED, fields: { "Resumo" => "da comissao" })
    @segunda.create_pendencies_for_candidate(@inscricao)
    enter_application(@inscricao)
  end

  def pagina
    admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token)
  end

  # O que o navegador manda da página aberta agora, com `valor` digitado em
  # todos os campos.
  def envio_da_pagina(valor)
    get edit_admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token)
    expect(response).to have_http_status(:ok)
    campos = Nokogiri::HTML(response.body).css("input[name^='record[']").map do |campo|
      [campo["name"], campo["name"].end_with?("[value]") ? valor : campo["value"].to_s]
    end
    Rack::Utils.parse_nested_query(URI.encode_www_form(campos)).fetch("record", {})
  end

  def gravar(record)
    put pagina, params: { record: record }
  end

  def valor
    @inscricao.filled_form.fields.reload.map(&:value)
  end

  # Nada gravado, nenhuma mensagem de inscrição alterada, e o motivo na página
  # que volta. O que ela traz do que foi digitado está em
  # apply_refused_form_spec.rb.
  def espera_envio_recusado(record)
    antes = estado
    gravar(record)
    expect(estado).to eq(antes)
    expect(Notifier).not_to have_received(:send_emails)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("errors.admissions.closed_form"))
  end

  def estado
    [
      valor, Admissions::AdmissionApplication.find(@inscricao.id).attributes,
      Admissions::AdmissionPhaseResult.count, Admissions::FilledForm.order(:id).pluck(:id, :is_filled, :updated_at),
      @inscricao.pendencies.order(:id).pluck(:id, :status),
    ]
  end

  def espera_gravado(esperado)
    expect(response).to redirect_to(pagina)
    expect(flash[:alert]).to be_nil
    expect(valor).to eq([esperado])
    expect(Notifier).to have_received(:send_emails).once
  end

  it "na fase que o deixa editar, só oferece e grava o formulário de inscrição" do
    aberta = envio_da_pagina("novo")
    expect(aberta.keys).to eq(["filled_form_attributes"])
    expect(response.body).not_to include("Resumo", "da comissao")

    expect { gravar(aberta) }.not_to change { Admissions::AdmissionPhaseResult.count }

    espera_gravado("novo")
  end

  it "grava antes das fases, no prazo de edição" do
    @inscricao.update!(admission_phase: nil)

    gravar(envio_da_pagina("novo"))

    espera_gravado("novo")
  end

  it "grava a página aberta numa fase, quando a seguinte também o deixa editar" do
    @inscricao.update!(admission_phase: @primeira)
    aberta = envio_da_pagina("novo")
    @inscricao.update!(admission_phase: @segunda)

    gravar(aberta)

    espera_gravado("novo")
  end

  describe "na fase que não o deixa editar" do
    before(:each) { @segunda.update!(candidate_can_edit: false) }

    it "não oferece o formulário para preencher" do
      expect(envio_da_pagina("novo")).to eq({})
      expect(response.body).to include("de antes")
    end

    it "não grava a página aberta antes das fases" do
      @inscricao.update!(admission_phase: nil)
      aberta = envio_da_pagina("novo")
      @inscricao.update!(admission_phase: @segunda)

      espera_envio_recusado(aberta)
    end

    it "não grava o pedido de carta" do
      espera_envio_recusado(letter_requests_attributes: { "0" => { name: "Recomendador", email: "carta@example.com" } })
      expect(@inscricao.letter_requests.count).to eq(0)
    end
  end
end
