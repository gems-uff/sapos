# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# O aviso de escolher o arquivo de novo so aparece quando algum arquivo
# recebido no envio recusado foi descartado. O campo de arquivo que esta num
# formulario que a tela mostra ao candidato so para leitura nunca recebe envio:
# o candidato erra um campo de texto do formulario da fase atual e nao perdeu
# arquivo nenhum.
RSpec.describe "Aviso de reenvio com arquivo so em formulario de leitura", type: :request do
  include AdmissionsScenarioHelpers

  let(:aviso) { I18n.t("admissions.apply.edit.upload_notice") }

  def telefone_template
    create_admission_template("Dados #{SecureRandom.hex(2)}", {
      "Telefone" => { field_type: Admissions::FormField::STRING, configuration: { required: true } }
    })
  end

  # Processo na fase atual, com o formulario de candidato da fase (Telefone).
  # Opcionalmente, uma fase anterior ja respondida e um formulario de
  # consolidacao na fase atual, os dois so de leitura para o candidato.
  def monta(main_fields:, fase_anterior_fields: nil, consolidation_fields: nil)
    template = create_admission_template("Inscricao", main_fields)
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "fase-aviso-#{SecureRandom.hex(4)}",
      form_template: template, start_date: Date.current - 40.days,
      end_date: Date.current - 10.days, edit_date: Date.current - 5.days
    )
    ordem = 1
    if fase_anterior_fields
      anterior = add_phase(@process, ordem, candidate_form: create_admission_template("Anterior", fase_anterior_fields))
      ordem += 1
    end
    consolidation_form = create_admission_template("Parecer", consolidation_fields) if consolidation_fields
    @phase = add_phase(@process, ordem, candidate_form: telefone_template, consolidation_form:)
    @application = create_application(@process, admission_phase: @phase, fields: { "Nome social" => "Ana" })
    if anterior
      create_phase_result(@application, anterior, Admissions::AdmissionPhaseResult::CANDIDATE,
        filled: true, fields: {})
    end
    @candidate = create_phase_result(
      @application, @phase, Admissions::AdmissionPhaseResult::CANDIDATE,
      filled: false, fields: { "Telefone" => "1234" }
    )
    if consolidation_form
      create_phase_result(
        @application, @phase, Admissions::AdmissionPhaseResult::CONSOLIDATION,
        filled: false, fields: {}, template: consolidation_form
      )
    end
  end

  def telefone
    @candidate.filled_form.fields.joins(:form_field).find_by!(form_field: { name: "Telefone" })
  end

  def enviar(valor)
    put admission_apply_path(admission_id: @process.simple_id, id: @application.token), params: { record: {
      results_attributes: { "0" => {
        id: @candidate.id, admission_phase_id: @phase.id,
        mode: Admissions::AdmissionPhaseResult::CANDIDATE,
        filled_form_attributes: {
          id: @candidate.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => { id: telefone.id, value: valor } }
        }
      } }
    } }
  end

  [
    ["linha 9: arquivo no formulario de consolidacao da fase atual",
      { main_fields: { "Nome social" => Admissions::FormField::STRING },
        consolidation_fields: { "Parecer PDF" => Admissions::FormField::FILE } }],
    ["linha 9: arquivo no formulario de inscricao, que a fase nao deixa editar",
      { main_fields: { "Nome social" => Admissions::FormField::STRING, "Curriculo" => Admissions::FormField::FILE } }],
    ["linha 9: arquivo no formulario de candidato de fase anterior",
      { main_fields: { "Nome social" => Admissions::FormField::STRING },
        fase_anterior_fields: { "Comprovante" => Admissions::FormField::FILE } }],
  ].each do |cenario, campos|
    describe cenario do
      before(:each) { monta(**campos) }

      it "nao pede arquivo de novo" do
        enviar("")

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("errorExplanation")
        expect(response.body).not_to include(aviso)
      end

      # Controle: a tela nao oferece campo de arquivo ao candidato.
      it "nao oferece campo de arquivo" do
        enviar("")

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('type="file"')
      end

      # Controle: o cenario monta e o envio valido grava.
      it "grava o envio valido" do
        enviar("2222-3333")

        expect(response).to have_http_status(:redirect)
        expect(telefone.value).to eq("2222-3333")
      end
    end
  end
end
