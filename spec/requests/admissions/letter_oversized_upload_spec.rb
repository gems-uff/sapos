# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A carta recusada volta na mesma tela. O arquivo recusado fica em cache no
# registro (a validacao nao o apaga, para o erro sobreviver a segunda passada),
# e a tela o mostraria como anexado: campo escondido, botao de remover e o
# file_cache, que o envio seguinte nao aceita. Quem recomenda reenviaria e a
# carta seria gravada sem o arquivo. A tela volta com os campos de arquivo como
# estao gravados e pede que o arquivo seja escolhido de novo, como a inscricao.
RSpec.describe "Carta com arquivo acima do limite", type: :request do
  before(:each) do
    @letter_template = FactoryBot.create(:form_template, name: "Carta", template_type: "Carta de Recomendação")
    @campo = FactoryBot.create(
      :form_field, form_template: @letter_template, name: "Carta em PDF",
      field_type: Admissions::FormField::FILE, configuration: "{}"
    )
    @process = FactoryBot.create(
      :admission_process, simple_url: "mestrado-carta-arquivo", letter_template: @letter_template,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days
    )
    application = FactoryBot.create(:admission_application, admission_process: @process, name: "Candidata Carta")
    @carta = FactoryBot.create(
      :letter_request, admission_application: application, name: "Recomendador Um",
      filled_form: FactoryBot.create(:filled_form, form_template: @letter_template, is_filled: false)
    )
    CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
  end

  def carta_path
    admission_letter_path(admission_id: @process.simple_id, id: @carta.access_token)
  end

  def arquivo_de(bytes)
    tmp = Tempfile.new(["carta", ".pdf"])
    tmp.binmode
    tmp.write("0" * bytes)
    tmp.rewind
    Rack::Test::UploadedFile.new(tmp.path, "application/pdf")
  end

  def enviar(arquivo)
    put carta_path, params: {
      record: {
        name: @carta.name, email: @carta.email,
        filled_form_attributes: {
          id: @carta.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => { form_field_id: @campo.id, file: arquivo } },
        },
      },
    }
  end

  it "volta com o campo vazio e pede o arquivo de novo" do
    enviar(arquivo_de(2.megabytes))

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("não pode ser maior do que 1MB")
    expect(response.body).not_to include("remove-file-btn")
    expect(response.body).not_to match(/name="[^"]*\[file_cache\]"[^>]*value="[^"]+"/)
    expect(response.body).to include(I18n.t("admissions.apply.edit.upload_notice"))
    expect(@carta.filled_form.reload.is_filled).to be(false)
  end

  # Controle: dentro do limite a carta e gravada com o arquivo. Sem ele, uma
  # tela que recusasse toda carta com arquivo deixaria o exemplo acima verde.
  it "grava a carta com o arquivo dentro do limite" do
    enviar(arquivo_de(512.kilobytes))

    expect(response).to redirect_to(admissions_path)
    campo = @carta.filled_form.reload.fields.find_by(form_field_id: @campo.id)
    expect(campo.file).to be_present
  end
end
