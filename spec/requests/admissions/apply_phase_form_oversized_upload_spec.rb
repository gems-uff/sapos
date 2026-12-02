# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# O formulario de fase que o candidato preenche volta na mesma tela quando o
# servidor recusa o envio. O arquivo recusado fica em cache no registro (a
# validacao nao o apaga, para o erro sobreviver a segunda passada), e a tela o
# mostraria como anexado: botao de remover e file_cache, que o envio seguinte
# nao aceita. A tela volta com os campos de arquivo como estao gravados e pede
# que o arquivo seja escolhido de novo, como no formulario de inscricao.
RSpec.describe "Formulario de fase do candidato com arquivo acima do limite", type: :request do
  include AdmissionsScenarioHelpers

  before(:each) do
    template = create_admission_template("Inscricao", { "Nome social" => Admissions::FormField::STRING })
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "fase-arquivo-#{SecureRandom.hex(4)}",
      form_template: template, start_date: Date.current - 40.days,
      end_date: Date.current - 10.days, edit_date: Date.current - 5.days
    )
    @phase = add_phase(@process, 1,
      candidate_form: create_admission_template("Documentos", {
        "Comprovante" => Admissions::FormField::FILE
      })
    )
    @application = create_application(@process, admission_phase: @phase, fields: { "Nome social" => "Ana" })
    @candidate = create_phase_result(
      @application, @phase, Admissions::AdmissionPhaseResult::CANDIDATE,
      filled: false, fields: { "Comprovante" => "" }
    )
    CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
  end

  def campo
    @candidate.filled_form.fields.joins(:form_field).find_by!(form_field: { name: "Comprovante" })
  end

  def arquivo_de(bytes)
    tmp = Tempfile.new(["comprovante", ".pdf"])
    tmp.binmode
    tmp.write("0" * bytes)
    tmp.rewind
    Rack::Test::UploadedFile.new(tmp.path, "application/pdf")
  end

  def enviar(arquivo)
    put admission_apply_path(admission_id: @process.simple_id, id: @application.token), params: { record: {
      results_attributes: { "0" => {
        id: @candidate.id, admission_phase_id: @phase.id,
        mode: Admissions::AdmissionPhaseResult::CANDIDATE,
        filled_form_attributes: {
          id: @candidate.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => { id: campo.id, file: arquivo } }
        }
      } }
    } }
  end

  it "volta com o campo vazio e pede o arquivo de novo" do
    enviar(arquivo_de(2.megabytes))

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("não pode ser maior do que 1MB")
    expect(response.body).not_to include("remove-file-btn")
    expect(response.body).not_to match(/name="[^"]*\[file_cache\]"[^>]*value="[^"]+"/)
    expect(response.body).to include(I18n.t("admissions.apply.edit.upload_notice"))
  end

  # Controle: dentro do limite o arquivo e gravado. Sem ele, uma tela que
  # recusasse todo envio com arquivo deixaria o exemplo acima verde.
  it "grava o arquivo dentro do limite" do
    enviar(arquivo_de(512.kilobytes))

    expect(response).to have_http_status(:redirect)
    expect(campo.file).to be_present
  end
end
