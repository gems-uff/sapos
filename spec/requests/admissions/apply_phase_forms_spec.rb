# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Quais formulários de fase o candidato preenche pela página da inscrição: o da
# fase em curso, enquanto ela não tem resultado. Os das fases já percorridas
# ficam para leitura, mesmo na fase que deixa o candidato editar: ela abre o
# formulário de inscrição. O envio que traz formulário fechado, de fase ou de
# inscrição, é recusado inteiro, com o motivo. A regra da comissão, na edição interna, está
# em admission_application_phase_forms_spec.rb.
RSpec.describe "Formulários de fase na página do candidato", type: :request do
  before(:each) do
    allow(Notifier).to receive(:send_emails)

    inscricao = create_admission_template("Inscricao", { "Dado" => Admissions::FormField::STRING })
    @processo = create_closed_admission_process(
      inscricao, simple_url: "fases-do-candidato", require_session: false, edit_date: Date.current + 5.days
    )
    @primeira, @segunda = [1, 2].map do |ordem|
      complemento = create_admission_template("Complemento #{ordem}", { "Extra #{ordem}" => Admissions::FormField::STRING })
      add_phase(@processo, ordem, candidate_form: complemento, candidate_can_edit: true)
    end
    @inscricao = create_application(
      @processo, name: "Candidata", fields: { "Dado" => "de antes" }, admission_phase: @segunda
    )
    @formularios = [[@primeira, "Extra 1"], [@segunda, "Extra 2"]].to_h do |fase, campo|
      [fase, create_phase_result(@inscricao, fase, Admissions::AdmissionPhaseResult::CANDIDATE, fields: { campo => "de antes" })]
    end
    @segunda.create_pendencies_for_candidate(@inscricao)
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

  def fases_oferecidas(record)
    record.fetch("results_attributes", {}).values.map { |entrada| Admissions::AdmissionPhase.find(entrada["admission_phase_id"]) }
  end

  def entrada(fase, valor)
    formulario = @formularios.fetch(fase)
    campo = formulario.filled_form.fields.first
    {
      id: formulario.id, admission_phase_id: fase.id, mode: formulario.mode,
      filled_form_attributes: {
        id: formulario.filled_form.id, enable_submission: "1",
        fields_attributes: { "0" => { id: campo.id, form_field_id: campo.form_field_id, value: valor } },
      },
    }
  end

  def envio(fases, valor)
    { results_attributes: fases.each_with_index.to_h { |fase, i| [i.to_s, entrada(fase, valor)] } }
  end

  def gravar(record)
    put pagina, params: { record: record }
  end

  # O valor do formulário de inscrição e o do formulário de cada fase.
  def valores
    [@inscricao.filled_form, *@formularios.values.map(&:filled_form)]
      .map { |formulario| formulario.fields.reload.map(&:value) }.flatten
  end

  def fechado
    I18n.t("errors.admissions.closed_form")
  end

  # Nada gravado, nem o que a fase em curso aceitaria, nenhuma mensagem de
  # inscrição alterada, e o motivo na página que volta. O que ela traz do que foi
  # digitado está em apply_refused_form_spec.rb.
  def espera_envio_recusado(record)
    antes = estado
    gravar(record)
    expect(estado).to eq(antes)
    expect(Notifier).not_to have_received(:send_emails)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(fechado)
  end

  def estado
    [
      valores, Admissions::AdmissionApplication.find(@inscricao.id).attributes,
      Admissions::AdmissionPhaseResult.count, Admissions::FilledForm.order(:id).pluck(:id, :is_filled, :updated_at),
      @inscricao.pendencies.order(:id).pluck(:id, :status),
    ]
  end

  def espera_gravado(*esperados)
    expect(response).to redirect_to(pagina)
    expect(flash[:alert]).to be_nil
    expect(valores).to eq(esperados)
  end

  it "só oferece o formulário da fase em curso, e mostra para leitura o da anterior" do
    expect(fases_oferecidas(envio_da_pagina("novo"))).to eq([@segunda])
    expect(response.body).to include("Extra 1")
  end

  it "não altera o formulário da fase anterior" do
    espera_envio_recusado(envio([@primeira], "novo"))
  end

  it "não altera nada quando o envio traz os das duas fases" do
    espera_envio_recusado(envio([@primeira, @segunda], "novo"))
  end

  it "não grava a página aberta na fase anterior, e grava a recarregada" do
    @inscricao.update!(admission_phase: @primeira)
    aberta = envio_da_pagina("novo")
    expect(fases_oferecidas(aberta)).to eq([@primeira])
    @inscricao.update!(admission_phase: @segunda)

    espera_envio_recusado(aberta)

    gravar(envio_da_pagina("novo"))
    espera_gravado("novo", "de antes", "novo")
  end

  Admissions::AdmissionApplication::END_OF_PHASE_STATUSES.each do |status|
    it "não altera formulário de fase nenhum na inscrição em #{status}" do
      @inscricao.update!(status: status)

      expect(fases_oferecidas(envio_da_pagina("novo"))).to eq([])
      [@primeira, @segunda].each { |fase| espera_envio_recusado(envio([fase], "novo")) }
    end
  end

  describe "na fase que não deixa o candidato editar a inscrição" do
    before(:each) { @segunda.update!(candidate_can_edit: false) }

    it "não altera nada quando o envio traz também o formulário da fase anterior" do
      espera_envio_recusado(envio([@primeira, @segunda], "novo"))
    end

    it "controle: grava o que a página manda, só o formulário da fase em curso" do
      gravar(envio_da_pagina("novo"))

      espera_gravado("de antes", "de antes", "novo")
    end
  end

  # A página aberta quando a inscrição ainda deixava editar o formulário
  # principal, e gravada depois que ela passou a uma fase que não o deixa.
  describe "o formulário de inscrição que a fase em curso não deixa editar" do
    before(:each) { @segunda.update!(candidate_can_edit: false) }

    def aberta_antes(**inscricao)
      @inscricao.update!(inscricao)
      envio_da_pagina("novo").tap { @inscricao.update!(admission_phase: @segunda) }
    end

    it "não grava a página aberta antes das fases, e grava a recarregada" do
      aberta = aberta_antes(admission_phase: nil)
      expect(aberta.keys).to eq(["filled_form_attributes"])

      espera_envio_recusado(aberta)

      gravar(envio_da_pagina("novo"))
      espera_gravado("de antes", "de antes", "novo")
      expect(Notifier).to have_received(:send_emails).once
    end

    it "não grava nada quando o envio traz também o formulário da fase em curso" do
      principal = aberta_antes(admission_phase: nil)

      espera_envio_recusado(envio_da_pagina("novo").merge(principal))
    end

    it "não grava o pedido de carta" do
      espera_envio_recusado(letter_requests_attributes: { "0" => { name: "Recomendador", email: "carta@example.com" } })
      expect(@inscricao.letter_requests.count).to eq(0)
    end

    it "controle: grava o formulário de inscrição na fase que o deixa editar" do
      @segunda.update!(candidate_can_edit: true)

      gravar(aberta_antes(admission_phase: nil))

      espera_gravado("novo", "de antes", "de antes")
      expect(Notifier).to have_received(:send_emails).once
    end
  end

  it "controle: grava juntos o formulário de inscrição e o da fase em curso" do
    campo = @inscricao.filled_form.fields.first
    gravar(envio([@segunda], "novo").merge(filled_form_attributes: {
      id: @inscricao.filled_form.id, enable_submission: "1",
      fields_attributes: { "0" => { id: campo.id, form_field_id: campo.form_field_id, value: "novo" } },
    }))

    espera_gravado("novo", "de antes", "novo")
  end

  it "grava o que a página manda, com o formulário de inscrição e o da fase em curso" do
    gravar(envio_da_pagina("novo"))

    espera_gravado("novo", "de antes", "novo")
  end

  it "controle: grava o formulário da fase em curso quando a consolidação deu erro" do
    @inscricao.update!(status: Admissions::AdmissionApplication::ERROR)

    gravar(envio([@segunda], "novo"))

    espera_gravado("de antes", "de antes", "novo")
  end

  it "controle: volta a gravar o da primeira fase quando a inscrição volta a ela" do
    @inscricao.undo_consolidation
    expect(@inscricao.reload.admission_phase).to eq(@primeira)

    gravar(envio_da_pagina("novo"))

    espera_gravado("novo", "novo", "de antes")
  end

  it "controle: grava o formulário de inscrição, no prazo de edição, antes das fases" do
    @inscricao.update!(admission_phase: nil)

    gravar(envio_da_pagina("novo"))

    espera_gravado("novo", "de antes", "de antes")
  end

  it "só oferece e grava o formulário de inscrição na fase que o deixa editar e não tem o do candidato" do
    @segunda.update!(candidate_form: nil)

    aberta = envio_da_pagina("novo")
    expect(fases_oferecidas(aberta)).to eq([])
    gravar(aberta)

    espera_gravado("novo", "de antes", "de antes")
  end
end
