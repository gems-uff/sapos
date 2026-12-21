# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #604, item 2: o rascunho dispensa so o "obrigatorio em branco"
# (FilledFormField::DRAFT_SKIPPED_ERRORS). Formato, tamanho e extensao continuam
# valendo. Cada tipo de campo que tem uma dessas conferencias aparece aqui; se um
# erro novo de obrigatoriedade for criado, o exemplo do tipo dele acusa.
RSpec.describe "Rascunho da inscricao: conferencia por tipo de campo", type: :request do
  include AdmissionsScenarioHelpers

  before(:each) do
    CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
  end

  def montar(tipo, configuracao)
    template = create_admission_template("Inscricao", {
      "Campo" => { field_type: tipo, configuration: configuracao },
    })
    @campo = template.fields.find_by!(name: "Campo")
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "campos-#{SecureRandom.hex(4)}",
      form_template: template, require_session: false,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days,
      edit_date: Date.current + 20.days
    )
  end

  def enviar(entrada, rascunho:)
    params = { record: {
      name: "ZZ Pessoa", email: "zzcampos@example.com",
      filled_form_attributes: {
        enable_submission: "1",
        fields_attributes: { "0" => { form_field_id: @campo.id }.merge(entrada) },
      },
    } }
    params[:save_draft] = "1" if rascunho
    post admission_apply_index_path(admission_id: @process.simple_id), params: params
  end

  def arquivo_de(bytes)
    tmp = Tempfile.new(["zzanexo", ".pdf"])
    tmp.binmode
    tmp.write("0" * bytes)
    tmp.rewind
    Rack::Test::UploadedFile.new(tmp.path, "application/pdf")
  end

  def png
    Rack::Test::UploadedFile.new(Rails.root.join("spec", "fixtures", "user.png"), "image/png")
  end

  def campo_gravado
    Admissions::AdmissionApplication.find_by!(email: "zzcampos@example.com")
      .filled_form.fields.find_by!(form_field_id: @campo.id)
  end

  checkbox = Admissions::FormField::COLLECTION_CHECKBOX

  # nome, tipo, configuracao, envio
  [
    ["texto obrigatorio em branco", Admissions::FormField::STRING, { required: true }, { value: "" }],
    ["arquivo obrigatorio sem arquivo", Admissions::FormField::FILE, { required: true }, {}],
    ["checkbox obrigatorio sem marca", checkbox, { values: %w[A B], required: true }, {}],
    ["checkbox abaixo do minimo", checkbox, { values: %w[A B C], minselection: 2 }, { list: ["A"] }],
    ["cidade obrigatoria em branco", Admissions::FormField::CITY, { required: true }, { value: "" }],
    ["residencia obrigatoria em branco", Admissions::FormField::RESIDENCY, { required: true }, { value: "" }],
  ].each do |nome, tipo, configuracao, entrada|
    describe nome do
      before(:each) { montar(tipo, configuracao) }

      it "controle: sem rascunho e recusado" do
        expect { enviar(entrada, rascunho: false) }
          .not_to change(Admissions::AdmissionApplication, :count)
        expect(response).to have_http_status(:ok)
      end

      it "e gravado como rascunho" do
        expect { enviar(entrada, rascunho: true) }
          .to change(Admissions::AdmissionApplication, :count).by(1)
        expect(response).to have_http_status(:redirect)
        expect(campo_gravado.filled_form.is_filled).to be(false)
      end
    end
  end

  # Valor parcial: o primeiro segmento vem, o segundo (estado, numero) nao. Cobre
  # state_blank e number_blank, que so disparam com *_required ligado.
  [
    ["cidade com estado obrigatorio e so a cidade", Admissions::FormField::CITY,
     { required: true, state_required: true }, { value: "Rio" }],
    ["residencia com numero obrigatorio e so a rua", Admissions::FormField::RESIDENCY,
     { required: true, number_required: true }, { value: "Rua A" }],
  ].each do |nome, tipo, configuracao, entrada|
    describe nome do
      before(:each) { montar(tipo, configuracao) }

      it "controle: sem rascunho e recusado" do
        expect { enviar(entrada, rascunho: false) }
          .not_to change(Admissions::AdmissionApplication, :count)
        expect(response).to have_http_status(:ok)
      end

      it "e gravado como rascunho" do
        expect { enviar(entrada, rascunho: true) }
          .to change(Admissions::AdmissionApplication, :count).by(1)
        expect(response).to have_http_status(:redirect)
        expect(campo_gravado.value).to eq(entrada[:value])
      end
    end
  end

  # O que o rascunho nao dispensa.
  [
    ["numero invalido", Admissions::FormField::NUMBER, {}, { value: "abc" }],
    ["data invalida", Admissions::FormField::DATE, {}, { value: "31/02/2026" }],
    ["checkbox acima do maximo", checkbox, { values: %w[A B C], maxselection: 1 }, { list: %w[A B] }],
  ].each do |nome, tipo, configuracao, entrada|
    it "continua recusando: #{nome}" do
      montar(tipo, configuracao)

      expect { enviar(entrada, rascunho: true) }
        .not_to change(Admissions::AdmissionApplication, :count)
      expect(response).to have_http_status(:ok)
    end
  end

  it "continua recusando: extensao de arquivo fora da lista" do
    montar(Admissions::FormField::FILE, { values: [".pdf"] })

    expect { enviar({ file: png }, rascunho: true) }
      .not_to change(Admissions::AdmissionApplication, :count)
    expect(response).to have_http_status(:ok)
  end

  it "continua recusando: arquivo acima do limite" do
    montar(Admissions::FormField::FILE, {})

    expect { enviar({ file: arquivo_de(2.megabytes) }, rascunho: true) }
      .not_to change(Admissions::AdmissionApplication, :count)
    expect(response).to have_http_status(:ok)
  end

  # Controles positivos: o valor valido passa no rascunho.
  it "grava o numero valido" do
    montar(Admissions::FormField::NUMBER, {})
    enviar({ value: "12" }, rascunho: true)
    expect(campo_gravado.value).to eq("12")
  end

  it "grava a data valida" do
    montar(Admissions::FormField::DATE, {})
    enviar({ value: "25/12/2026" }, rascunho: true)
    expect(campo_gravado.value).to eq("25/12/2026")
  end

  it "grava de vez o arquivo valido, sem passar por referencia" do
    montar(Admissions::FormField::FILE, { required: true })
    enviar({ file: arquivo_de(100.kilobytes) }, rascunho: true)

    expect(response).to have_http_status(:redirect)
    expect(campo_gravado.file).to be_present
    expect(campo_gravado.filled_form.is_filled).to be(false)
  end
end
