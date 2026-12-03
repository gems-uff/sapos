# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# O aviso de escolher o arquivo de novo so faz sentido quando o candidato tem
# campo de arquivo para preencher. O formulario de consolidacao (e os demais da
# comissao) pode ter campo de arquivo, mas o candidato nao o edita.
RSpec.describe "Aviso de reenvio com arquivo so no formulario da comissao", type: :request do
  include AdmissionsScenarioHelpers

  before(:each) do
    template = create_admission_template("Inscricao", {
      "Nome social" => { field_type: Admissions::FormField::STRING, configuration: { required: true } }
    })
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "fase-aviso-#{SecureRandom.hex(4)}",
      form_template: template, start_date: Date.current - 40.days,
      end_date: Date.current - 10.days, edit_date: Date.current - 5.days
    )
    consolidation_form = create_admission_template("Parecer", { "Parecer PDF" => Admissions::FormField::FILE })
    @phase = add_phase(@process, 1,
      candidate_form: create_admission_template("Dados", {
        "Telefone" => { field_type: Admissions::FormField::STRING, configuration: { required: true } }
      }),
      consolidation_form: consolidation_form
    )
    @application = create_application(@process, admission_phase: @phase, fields: { "Nome social" => "Ana" })
    @candidate = create_phase_result(
      @application, @phase, Admissions::AdmissionPhaseResult::CANDIDATE,
      filled: false, fields: { "Telefone" => "1234" }
    )
    create_phase_result(
      @application, @phase, Admissions::AdmissionPhaseResult::CONSOLIDATION,
      filled: false, fields: {}, template: consolidation_form
    )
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

  it "nao pede arquivo de novo quando o candidato nao tem campo de arquivo" do
    enviar("")

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include(I18n.t("admissions.apply.edit.upload_notice"))
  end

  # Controle: o cenario monta e o envio valido grava.
  it "grava o envio valido" do
    enviar("2222-3333")

    expect(response).to have_http_status(:redirect)
    expect(telefone.value).to eq("2222-3333")
  end
end
