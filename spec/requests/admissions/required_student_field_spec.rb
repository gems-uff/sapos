# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Campo de aluno que tem widget proprio perde o required no caminho ate o HTML.
#
# _as_student_field calcula options[:required] a partir da configuracao e
# entrega ao active_scaffold_input_for. Quando a coluna tem override -- e
# identity_issuing_place tem, custom_identity_issuing_place_form_column --, quem
# monta o input e o parcial do widget, que le de options apenas name, id e
# class. O required fica pelo caminho e o input chega ao navegador sem ele.
#
# O servidor continua exigindo o campo (validate_value_required, pelo ramo
# STUDENT_FIELD). Entao o navegador deixa submeter em branco, o servidor recusa,
# o formulario volta renderizado -- e aos olhos do candidato nada aconteceu. E o
# mesmo sintoma silencioso do campo de arquivo obrigatorio, por outro caminho.
RSpec.describe "Admissions required student field", type: :request do
  def processo_com(simple_url, campo)
    template = FactoryBot.create(:form_template, name: "Inscrição")
    FactoryBot.create(:form_field, form_template: template, **campo)
    FactoryBot.create(
      :admission_process, name: "Mestrado 2026.2",
      simple_url:, form_template: template,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days,
      edit_date: Date.current + 20.days
    )
  end

  # Um campo por processo: assim o input do campo e o unico cujo name termina em
  # [value], e a medida nao depende da ordem em que o template os monta.
  def input_do(processo)
    get new_admission_apply_path(admission_id: processo.simple_id)
    Nokogiri::HTML(response.body).css("input").find do |input|
      input["name"].to_s.end_with?("[value]")
    end
  end

  def processo_local_de_expedicao
    processo_com("mestrado-local-expedicao", {
      name: "Local de expedição",
      field_type: Admissions::FormField::STUDENT_FIELD,
      configuration: { field: "identity_issuing_place", required: true }.to_json
    })
  end

  # Controle. Sem ele, "o input nao tem required" passaria tambem se o required
  # tivesse sumido de todo campo do formulario, ou se o seletor estivesse
  # pegando o input errado.
  it "marks a plain required field as required" do
    processo = processo_com("mestrado-texto", {
      name: "Naturalidade", field_type: Admissions::FormField::STRING,
      configuration: { required: true }.to_json
    })

    expect(input_do(processo)["required"]).to be_present
  end

  it "renders the issuing place field" do
    expect(input_do(processo_local_de_expedicao)).to be_present
  end

  it "marks the issuing place field as required" do
    expect(input_do(processo_local_de_expedicao)["required"]).to be_present
  end

  # A obrigatoriedade no servidor e o que segura o dado; o required da tela so
  # avisa antes. Este exemplo fixa esse lado para que a correcao do HTML nao
  # seja confundida com autorizacao para afrouxar a validacao.
  it "still refuses a blank issuing place on the server" do
    processo = processo_local_de_expedicao
    campo = processo.form_template.fields.first

    expect {
      submete(processo, campo, "")
    }.not_to change { Admissions::AdmissionApplication.count }
  end

  def processo_com_comprovante(obrigatorio: false)
    processo = processo_local_de_expedicao
    campo = processo.form_template.fields.first
    arquivo = FactoryBot.create(
      :form_field, form_template: processo.form_template, name: "Comprovante",
      field_type: Admissions::FormField::FILE,
      configuration: { required: obrigatorio }.to_json
    )
    [processo, campo, arquivo]
  end

  def input_de_arquivo
    Nokogiri::HTML(response.body).at_css("input[type=file]")
  end

  def cache_do_anexo
    Nokogiri::HTML(response.body)
      .at_css("input[type=hidden][name$='[file_ref]']")&.[]("value")
  end

  it "keeps an already uploaded file when the submission is refused" do
    processo, campo, arquivo = processo_com_comprovante

    expect { submete(processo, campo, "", arquivo:, envia: "zz_comprovante.png") }
      .not_to change { Admissions::AdmissionApplication.count }

    expect(cache_do_anexo).to be_present
    expect(cache_do_anexo).to end_with(".png")
    expect(response.body).not_to include(
      I18n.t("admissions.apply.edit.upload_notice"))
  end

  it "shows a retained file by name, without a download link" do
    processo, campo, arquivo = processo_com_comprovante
    submete(processo, campo, "", arquivo:, envia: "zz_comprovante.png")

    controles = Nokogiri::HTML(response.body).at_css(".carrierwave_controls")
    expect(controles.at_css("a[href^='/files/']")).to be_nil
    expect(controles.text).to include("zz_comprovante.png")
  end

  it "stores the retained file when the corrected form is sent without it" do
    processo, campo, arquivo = processo_com_comprovante
    submete(processo, campo, "", arquivo:, envia: "zz_comprovante.png")
    cache = cache_do_anexo
    expect(cache).to be_present

    expect { submete(processo, campo, "Rio", arquivo:, cache:) }
      .to change { Admissions::AdmissionApplication.count }.by(1)
    anexo = Admissions::AdmissionApplication.last.filled_form.fields
      .find { |f| f.form_field_id == arquivo.id }
    expect(anexo.file).to be_present
    expect(anexo.file.file.filename).to eq "zz_comprovante.png"
  end

  it "prefers the file sent now over the retained one" do
    processo, campo, arquivo = processo_com_comprovante
    submete(processo, campo, "", arquivo:, envia: "zz_antigo.png")
    cache = cache_do_anexo
    expect(cache).to be_present

    submete(processo, campo, "Rio", arquivo:, cache:, envia: "zz_novo.png", extra: "\0")
    anexo = Admissions::AdmissionApplication.last.filled_form.fields
      .find { |f| f.form_field_id == arquivo.id }
    expect(anexo.file.file.filename).to eq "zz_novo.png"
  end

  it "does not keep a file refused for its extension" do
    processo, campo, arquivo = processo_com_comprovante

    submete(processo, campo, "Rio", arquivo:, envia: "zz_comprovante.exe")

    expect(cache_do_anexo).to be_nil
    expect(response.body).to include("Comprovante")
    expect(response.body).to include(
      I18n.t("admissions.apply.edit.upload_notice"))
  end

  def submete(processo, campo, valor, arquivo: nil, envia: nil, cache: nil, extra: "", remover: false)
    campos = { "0" => { form_field_id: campo.id, value: valor } }
    if arquivo
      entrada = { form_field_id: arquivo.id }
      if envia
        caminho = File.join(Dir.mktmpdir, envia)
        File.binwrite(caminho, File.binread(Rails.root.join("spec", "fixtures", "user.png")) + extra)
        entrada[:file] = Rack::Test::UploadedFile.new(caminho, "image/png")
      end
      entrada[:file_ref] = cache if cache
      entrada[:remove_file] = "true" if remover
      campos["1"] = entrada
    end
    post admission_apply_index_path(admission_id: processo.simple_id), params: {
      commit: "Enviar inscrição",
      record: {
        name: "ZZ-TESTE Candidato", email: "zzteste@ic.uff.br",
        filled_form_attributes: {
          form_template_id: processo.form_template.id,
          enable_submission: "1", fields_attributes: campos
        }
      }
    }
  end

  [
    "1700000000-123456789012345-0001-0001/nada.png",
    "../../etc/passwd"
  ].each do |falso|
    it "ignores a file_ref that is not a stored file (#{falso})" do
      processo, campo, arquivo = processo_com_comprovante

      submete(processo, campo, "Rio", arquivo:, cache: falso)

      expect(response).to have_http_status(:found)
      anexo = Admissions::AdmissionApplication.last.filled_form.fields
        .find { |f| f.form_field_id == arquivo.id }
      expect(anexo.file).to be_blank
    end
  end

  # Controle da regra "amarrada a sessao": a referencia e de um arquivo que
  # existe de verdade, mas quem a manda nao e a sessao que o enviou. O controle
  # positivo (mesma sessao) e "stores the retained file when the corrected form
  # is sent without it".
  it "ignores a real file_ref sent from another session" do
    processo, campo, arquivo = processo_com_comprovante
    submete(processo, campo, "", arquivo:, envia: "zz_comprovante.png")
    ref = cache_do_anexo
    expect(ref).to be_present

    reset! # cookie novo: a sessao nova nao lembra do envio da primeira

    submete(processo, campo, "Rio", arquivo:, cache: ref)

    expect(response).to have_http_status(:found)
    anexo = Admissions::AdmissionApplication.last.filled_form.fields
      .find { |f| f.form_field_id == arquivo.id }
    expect(anexo.file).to be_blank
  end

  it "does not keep a photo refused for its extension" do
    processo, campo, _ = processo_com_comprovante
    foto = FactoryBot.create(
      :form_field, form_template: processo.form_template, name: "Foto",
      field_type: Admissions::FormField::STUDENT_FIELD,
      configuration: { field: "photo" }.to_json
    )

    submete(processo, campo, "Rio", arquivo: foto, envia: "zz_foto.exe")

    expect(cache_do_anexo).to be_nil
  end

  it "drops the retained file when the candidate removes it" do
    processo, campo, arquivo = processo_com_comprovante
    submete(processo, campo, "", arquivo:, envia: "zz_comprovante.png")
    cache = cache_do_anexo
    expect(cache).to be_present

    expect { submete(processo, campo, "Rio", arquivo:, cache:, remover: true) }
      .to change { Admissions::AdmissionApplication.count }.by(1)
    anexo = Admissions::AdmissionApplication.last.filled_form.fields
      .find { |f| f.form_field_id == arquivo.id }
    expect(anexo.file).to be_blank
  end

  it "keeps a required file input required when nothing was sent" do
    processo, campo, arquivo = processo_com_comprovante(obrigatorio: true)

    submete(processo, campo, "", arquivo:)

    expect(input_de_arquivo["required"]).to be_present
  end

  it "does not require the browser to resend a retained required file" do
    processo, campo, arquivo = processo_com_comprovante(obrigatorio: true)
    submete(processo, campo, "", arquivo:, envia: "zz_comprovante.png")
    cache = cache_do_anexo
    expect(cache).to be_present
    expect(input_de_arquivo["required"]).to be_nil

    expect { submete(processo, campo, "Rio", arquivo:, cache:) }
      .to change { Admissions::AdmissionApplication.count }.by(1)
  end
end
