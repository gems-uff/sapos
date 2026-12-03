# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A inscricao passa duas vezes pela validacao do mesmo arquivo: o assign_form
# chama valid?, e o save do apply_controller revalida pela cadeia de autosave. A
# checagem de tamanho nao pode mexer no registro: se apagasse o arquivo recusado
# (como fazia, com self.file = nil), a segunda passada nao acharia mais o que
# recusar, e a inscricao seria aceita com o anexo descartado, sem erro nenhum
# para o candidato.
RSpec.describe "Admissions oversized upload", type: :request do
  before(:each) do
    @template = FactoryBot.create(:form_template, name: "Inscrição")
    @field = FactoryBot.create(
      :form_field, form_template: @template, name: "Currículo",
      field_type: Admissions::FormField::FILE, configuration: "{}"
    )
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado 2026.2",
      simple_url: "mestrado-arquivo-grande", form_template: @template,
      start_date: Time.zone.today - 10.days, end_date: Time.zone.today + 10.days,
      edit_date: Time.zone.today + 20.days
    )
  end

  def arquivo_de(bytes, nome = "curriculo")
    tmp = Tempfile.new([nome, ".pdf"])
    tmp.binmode
    tmp.write("0" * bytes)
    tmp.rewind
    Rack::Test::UploadedFile.new(tmp.path, "application/pdf")
  end

  def inscrever(arquivo)
    post admission_apply_index_path(admission_id: @process.simple_id), params: {
      commit: "Enviar inscrição",
      record: {
        name: "ZZ-TESTE Candidato", email: "zzteste@ic.uff.br",
        filled_form_attributes: {
          form_template_id: @template.id,
          enable_submission: "1",
          fields_attributes: {
            "0" => { form_field_id: @field.id, file: arquivo }
          }
        }
      }
    }
  end

  it "refuses a file above the configured limit" do
    CustomVariable.create!(variable: :max_upload_size_mb, value: "1")

    expect {
      inscrever(arquivo_de(2.megabytes))
    }.not_to change { Admissions::AdmissionApplication.count }
  end

  # Controle: dentro do limite a inscricao passa, com o arquivo preservado.
  # Sem ele, recusar toda inscricao com arquivo deixaria o exemplo acima verde.
  it "accepts a file within the configured limit" do
    CustomVariable.create!(variable: :max_upload_size_mb, value: "5")

    expect {
      inscrever(arquivo_de(1.megabyte))
    }.to change { Admissions::AdmissionApplication.count }.by(1)

    campo = Admissions::AdmissionApplication.last.filled_form.fields.first
    expect(campo.file).to be_present
  end

  # O arquivo recusado fica em cache no registro, e a tela o mostraria como
  # anexado: botao de remover e file_cache, que o envio seguinte nao aceita. A
  # tela volta com o campo como esta gravado e pede o arquivo de novo.
  describe "tela depois da recusa" do
    let(:aviso) { I18n.t("admissions.apply.edit.upload_notice") }
    let(:cache_preenchido) { /name="[^"]*\[file_cache\]"[^>]*value="[^"]+"/ }

    before(:each) do
      CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
    end

    it "volta da inscricao nova sem o arquivo recusado e com o aviso" do
      inscrever(arquivo_de(2.megabytes))

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("não pode ser maior do que 1MB")
      expect(response.body).not_to include("remove-file-btn")
      expect(response.body).not_to match(cache_preenchido)
      expect(response.body).to include(aviso)
    end

    it "volta da edicao com o arquivo gravado, nao com o recusado" do
      inscrever(arquivo_de(100.kilobytes, "gravado"))
      application = Admissions::AdmissionApplication.last
      campo = application.filled_form.fields.first
      gravado = campo.file.identifier

      put admission_apply_path(admission_id: @process.simple_id, id: application.token), params: {
        record: {
          filled_form_attributes: {
            id: application.filled_form.id,
            enable_submission: "1",
            fields_attributes: {
              "0" => { id: campo.id, form_field_id: @field.id, file: arquivo_de(2.megabytes, "recusado") }
            }
          }
        }
      }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("não pode ser maior do que 1MB")
      expect(response.body).not_to match(cache_preenchido)
      expect(response.body).not_to include("recusado")
      expect(response.body).to include(aviso)
      expect(campo.reload.file.identifier).to eq(gravado)
    end
  end
end
