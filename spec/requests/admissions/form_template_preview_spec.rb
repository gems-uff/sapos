# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A pre-visualizacao de formulario (action link fa-play da lista de
# formularios) nunca era aberta por nenhum exemplo (#720): o GET que mostra o
# formulario vazio e o POST/PATCH que valida o preenchido sem gravar nada.
RSpec.describe "Pre-visualizacao de formulario", type: :request do
  before(:each) do
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_administrador)], "adm.preview@ic.uff.br", "Adm"
    )
    @template = FactoryBot.create(:form_template, name: "Formulario Preview")
    @campo = FactoryBot.create(
      :form_field, form_template: @template, name: "Motivacao",
      configuration: { required: true }.to_json
    )
  end

  def preenchido(valor)
    {
      record: {
        form_template_id: @template.id,
        fields_attributes: { "0" => { form_field_id: @campo.id, value: valor } },
      },
    }
  end

  it "mostra o formulario vazio, sem aviso nem erro" do
    get preview_form_template_path(@template)

    expect(response).to have_http_status(:ok)
    html = Nokogiri::HTML(response.body)
    expect(html.at_css("form.preview")["action"]).to eq(preview_form_template_path(@template))
    expect(response.body).to include("Motivacao")
    expect(html.at_css(".messages-container .success")).to be_nil
    expect(html.at_css("#errorExplanation")).to be_nil
  end

  # O modelo nao tem campo de arquivo: nada a descartar, e o aviso de
  # escolher o arquivo de novo nao aparece.
  it "linha 14: acusa o campo obrigatorio vazio no envio, sem aviso de arquivo" do
    expect do
      post preview_form_template_path(@template), params: preenchido("")
    end.not_to change { Admissions::FilledForm.count }

    expect(response).to have_http_status(:ok)
    html = Nokogiri::HTML(response.body)
    expect(html.at_css("#errorExplanation")).to be_present
    expect(html.at_css(".messages-container .success")).to be_nil
    expect(response.body).not_to include(I18n.t("admissions.apply.edit.upload_notice"))
  end

  it "confirma o formulario valido sem gravar, tambem por PATCH" do
    expect do
      patch preview_form_template_path(@template), params: preenchido("Quero estudar")
    end.not_to change { Admissions::FilledForm.count }

    expect(response).to have_http_status(:ok)
    html = Nokogiri::HTML(response.body)
    expect(html.at_css(".messages-container .success").text).to eq(
      I18n.t("active_scaffold.admissions/form_template.preview.valid")
    )
    expect(html.at_css("#errorExplanation")).to be_nil
    expect(response.body).to include("Quero estudar")
  end

  # A pre-visualizacao nunca grava: todo arquivo recebido e descartado, valido
  # ou nao (o cache o mostraria como anexado, e ele sumiria no clique
  # seguinte), e o aviso de escolher o arquivo de novo aparece uma vez se, e so
  # se, algum arquivo foi descartado.
  describe "com campo de arquivo" do
    let(:aviso) { I18n.t("admissions.apply.edit.upload_notice") }

    before(:each) do
      @arquivo = FactoryBot.create(
        :form_field, form_template: @template, name: "Anexo",
        field_type: Admissions::FormField::FILE, configuration: "{}"
      )
      CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
    end

    def com_arquivo(bytes, motivacao: "Quero estudar")
      anexo = {}
      if bytes
        tmp = Tempfile.new(["zzanexo", ".pdf"])
        tmp.binmode
        tmp.write("0" * bytes)
        tmp.rewind
        anexo = { file: Rack::Test::UploadedFile.new(tmp.path, "application/pdf") }
      end
      {
        record: {
          form_template_id: @template.id,
          fields_attributes: {
            "0" => { form_field_id: @campo.id, value: motivacao },
            "1" => { form_field_id: @arquivo.id }.merge(anexo),
          },
        },
      }
    end

    def volta_vazio
      expect(response.body).not_to include("remove-file-btn")
      expect(response.body).not_to match(/name="[^"]*\[file_cache\]"[^>]*value="[^"]+"/)
      expect(response.body).not_to include("zzanexo")
    end

    it "linha 11: acusa o tamanho e volta com o campo vazio" do
      post preview_form_template_path(@template), params: com_arquivo(2.megabytes)

      expect(response.body).to include("não pode ser maior do que 1MB")
      volta_vazio
      expect(response.body.scan(aviso).size).to eq(1)
    end

    it "linha 11: arquivo dentro do limite com outro campo vazio volta com o campo vazio" do
      post preview_form_template_path(@template), params: com_arquivo(512.kilobytes, motivacao: "")

      expect(Nokogiri::HTML(response.body).at_css("#errorExplanation")).to be_present
      volta_vazio
      expect(response.body.scan(aviso).size).to eq(1)
    end

    it "linha 12: sem arquivo, outro campo vazio, sem aviso" do
      post preview_form_template_path(@template), params: com_arquivo(nil, motivacao: "")

      expect(Nokogiri::HTML(response.body).at_css("#errorExplanation")).to be_present
      volta_vazio
      expect(response.body).not_to include(aviso)
    end

    it "linha 13: confirma o formulario valido e descarta o arquivo, com aviso" do
      post preview_form_template_path(@template), params: com_arquivo(512.kilobytes)

      expect(Nokogiri::HTML(response.body).at_css(".messages-container .success")).to be_present
      volta_vazio
      expect(response.body.scan(aviso).size).to eq(1)
    end
  end
end
