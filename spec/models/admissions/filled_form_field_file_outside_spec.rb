# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# Arquivo novo so entra em campo que guarda arquivo (arquivo e foto do aluno).
# Linha ja gravada com arquivo em campo de texto continua editavel: a regra
# olha so o envio novo.
RSpec.describe Admissions::FilledFormField, "arquivo fora de campo de arquivo", type: :model do
  def upload
    Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/user.png"), "image/png")
  end

  def campo(field_type, configuration = nil)
    template = FactoryBot.create(:form_template)
    form_field = FactoryBot.create(:form_field, form_template: template,
      field_type: field_type, configuration: configuration)
    [FactoryBot.create(:filled_form, form_template: template), form_field]
  end

  def novo(field_type, configuration = nil)
    formulario, form_field = campo(field_type, configuration)
    FactoryBot.build(:filled_form_field, filled_form: formulario, form_field: form_field,
      value: nil, file: upload)
  end

  [Admissions::FormField::STRING, Admissions::FormField::TEXT,
   Admissions::FormField::NUMBER].each do |tipo|
    it "caso 4, linha 2: recusa o arquivo novo em campo #{tipo} sem arquivo gravado" do
      preenchido = novo(tipo)

      expect(preenchido).not_to be_valid
      expect(preenchido.errors.full_messages.join).to include(
        I18n.t("activerecord.errors.models.admissions/filled_form_field.file_not_accepted"))
    end
  end

  it "caso 4, linha 1: aceita o arquivo novo em campo de arquivo" do
    expect(novo(Admissions::FormField::FILE)).to be_valid
  end

  it "caso 4, linha 1: aceita a foto do aluno" do
    expect(novo(Admissions::FormField::STUDENT_FIELD, JSON.dump("field" => "photo"))).to be_valid
  end

  def gravado_em_campo_de_texto
    preenchido = novo(Admissions::FormField::STRING)
    preenchido.save!(validate: false)
    described_class.find(preenchido.id)
  end

  it "caso 4, linha 3: recusa o arquivo novo em campo de texto que ja tem arquivo gravado" do
    preenchido = gravado_em_campo_de_texto
    expect(preenchido.file).to be_present

    preenchido.file = upload

    expect(preenchido).not_to be_valid
    expect(preenchido.errors.full_messages.join).to include(
      I18n.t("activerecord.errors.models.admissions/filled_form_field.file_not_accepted"))
  end

  it "caso 4, linha 4: aceita a edicao sem arquivo novo na linha ja gravada com arquivo em campo de texto" do
    preenchido = gravado_em_campo_de_texto

    preenchido.value = nil
    expect(preenchido).to be_valid
    expect(preenchido.save).to be(true)
    expect(preenchido.reload.file).to be_present
  end

  it "caso 4, linha 5: remove_file tira o arquivo antigo do campo de texto" do
    preenchido = gravado_em_campo_de_texto

    preenchido.remove_file = "1"

    expect(preenchido.save).to be(true)
    expect(preenchido.reload.file).to be_blank
  end
end
