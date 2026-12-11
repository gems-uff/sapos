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

  it "caso 4, linha 4: aceita a edicao que nao preenche o campo, na linha ja gravada com arquivo em campo de texto" do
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

  def mensagem
    I18n.t("activerecord.errors.models.admissions/filled_form_field.file_not_accepted")
  end

  describe "caso 4, linha 2: arquivo novo com remove_file no mesmo envio" do
    # remove_file antes ou depois do arquivo: o hash do envio decide a ordem.
    [%i[remove_file file], %i[file remove_file]].each do |ordem|
      it "recusa em campo de texto sem arquivo gravado (#{ordem.join(", ")})" do
        formulario, form_field = campo(Admissions::FormField::STRING)
        gravada = FactoryBot.create(:filled_form_field, filled_form: formulario, form_field: form_field, value: "")
        linha = described_class.find(gravada.id)

        ordem.each { |atributo| linha.public_send("#{atributo}=", atributo == :file ? upload : "1") }

        expect(linha).not_to be_valid
        expect(linha.errors.full_messages.join).to include(mensagem)
      end
    end

    # O autosave do formulario so valida a linha alterada, e remove_file com
    # arquivo novo, numa linha sem arquivo gravado, nao altera a coluna: sem isto
    # a linha nem chega a validar.
    it "entra no autosave do formulario, que so valida a linha alterada" do
      formulario, form_field = campo(Admissions::FormField::STRING)
      gravada = FactoryBot.create(:filled_form_field, filled_form: formulario, form_field: form_field, value: "")
      linha = described_class.find(gravada.id)

      linha.assign_attributes(value: "", remove_file: "1", file: upload)

      expect(linha.changed_for_autosave?).to be(true)
    end

    it "controle: em campo de arquivo o autosave segue como antes (so a linha alterada)" do
      formulario, form_field = campo(Admissions::FormField::FILE)
      gravada = FactoryBot.create(:filled_form_field, filled_form: formulario, form_field: form_field, value: "")
      linha = described_class.find(gravada.id)

      linha.assign_attributes(value: "", remove_file: "1", file: upload)

      expect(linha.changed?).to be(false)
      expect(linha.changed_for_autosave?).to be(false)
    end

    it "controle: a linha de campo de texto sem envio nenhum nao entra no autosave" do
      formulario, form_field = campo(Admissions::FormField::STRING)
      gravada = FactoryBot.create(:filled_form_field, filled_form: formulario, form_field: form_field, value: "")

      expect(described_class.find(gravada.id).changed_for_autosave?).to be(false)
    end
  end

  describe "caso 4: o envio sem arquivo nao le o arquivo guardado" do
    def consultas_ao_arquivo_guardado
      consultas = []
      assinatura = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        consultas << payload[:sql] if payload[:sql].include?("carrier_wave_files")
      end
      yield
      consultas
    ensure
      ActiveSupport::Notifications.unsubscribe(assinatura)
    end

    it "caso 4, linha 4: a linha antiga com arquivo em campo de texto, sem alteracao, nao busca o arquivo" do
      linha = gravado_em_campo_de_texto
      expect(linha.read_attribute(:file)).to be_present

      mudou = nil
      consultas = consultas_ao_arquivo_guardado { mudou = linha.changed_for_autosave? }

      expect(mudou).to be(false)
      expect(consultas).to be_empty
    end

    it "caso 4, linha 4: a linha antiga com arquivo, com so o texto alterado, nao busca o arquivo ao decidir o autosave" do
      linha = gravado_em_campo_de_texto
      linha.value = "x"

      mudou = nil
      consultas = consultas_ao_arquivo_guardado { mudou = linha.changed_for_autosave? }

      expect(mudou).to be(true)
      expect(consultas).to be_empty
    end

    it "controle: o arquivo guardado existe e a busca e visivel ao contador" do
      linha = gravado_em_campo_de_texto

      consultas = consultas_ao_arquivo_guardado { linha.file.present? }

      expect(consultas).not_to be_empty
    end

    it "controle: o arquivo novo, sem remove_file, ja altera a coluna e entra no autosave" do
      formulario, form_field = campo(Admissions::FormField::STRING)
      gravada = FactoryBot.create(:filled_form_field, filled_form: formulario, form_field: form_field, value: "")
      linha = described_class.find(gravada.id)

      linha.file = upload

      expect(linha.remove_file?).to be(false)
      expect(linha.will_save_change_to_file?).to be(true)
      expect(linha.changed_for_autosave?).to be(true)
    end

    it "controle: remove_file sem arquivo novo, em linha sem arquivo gravado, nao entra no autosave" do
      formulario, form_field = campo(Admissions::FormField::STRING)
      gravada = FactoryBot.create(:filled_form_field, filled_form: formulario, form_field: form_field, value: "")
      linha = described_class.find(gravada.id)

      linha.remove_file = "1"

      expect(linha.changed_for_autosave?).to be(false)
    end

    it "controle: linha de campo de texto sem arquivo nao consulta o arquivo guardado" do
      formulario, form_field = campo(Admissions::FormField::STRING)
      gravada = FactoryBot.create(:filled_form_field, filled_form: formulario, form_field: form_field, value: "x")
      linha = described_class.find(gravada.id)

      consultas = consultas_ao_arquivo_guardado { linha.changed_for_autosave? }

      expect(consultas).to be_empty
    end

    it "controle: linha cujo campo sumiu nao entra no autosave, sem erro" do
      formulario, form_field = campo(Admissions::FormField::STRING)
      gravada = FactoryBot.create(:filled_form_field, filled_form: formulario, form_field: form_field, value: "")
      gravada.update_columns(form_field_id: 0)
      linha = described_class.find(gravada.id)
      linha.assign_attributes(remove_file: "1", file: upload)

      expect(linha.form_field).to be_nil
      expect(linha.changed_for_autosave?).to be_falsey
    end
  end

  describe "caso 4, linha 6: troca da linha com arquivo para campo que nao guarda" do
    def linha_com_arquivo
      template = FactoryBot.create(:form_template)
      anexo = FactoryBot.create(:form_field, form_template: template, field_type: Admissions::FormField::FILE,
        name: "Anexo")
      texto = FactoryBot.create(:form_field, form_template: template, field_type: Admissions::FormField::STRING,
        name: "Apelido")
      formulario = FactoryBot.create(:filled_form, form_template: template)
      gravada = FactoryBot.create(:filled_form_field, filled_form: formulario, form_field: anexo,
        value: nil, file: upload)
      [described_class.find(gravada.id), anexo, texto]
    end

    it "recusa a linha que guarda arquivo passada para campo de texto" do
      linha, _anexo, texto = linha_com_arquivo
      expect(linha.file).to be_present

      linha.form_field = texto

      expect(linha).not_to be_valid
      expect(linha.errors.full_messages.join).to include(mensagem)
    end

    it "controle: a linha com arquivo passada para outro campo de arquivo e aceita" do
      linha, anexo, _texto = linha_com_arquivo
      outro = FactoryBot.create(:form_field, form_template: anexo.form_template,
        field_type: Admissions::FormField::FILE, name: "Outro anexo")

      linha.form_field = outro

      expect(linha).to be_valid
    end

    it "controle: a linha sem arquivo passada para campo de texto e aceita" do
      linha, _anexo, texto = linha_com_arquivo
      linha.update_columns(file: nil)
      linha = described_class.find(linha.id)

      linha.form_field = texto

      expect(linha.file).to be_blank
      expect(linha).to be_valid
    end

    it "controle: com remove_file a troca para campo de texto e aceita, porque o arquivo sai" do
      linha, _anexo, texto = linha_com_arquivo

      linha.assign_attributes(form_field_id: texto.id, remove_file: "1")

      expect(linha).to be_valid
    end
  end

  describe "caso 4, linha 2: cada metade da conferencia do arquivo novo" do
    # Em linha ja gravada, so o file_cache (sem a coluna) com remove_file nao
    # altera nada para o Rails: a conferencia depende do changed_for_autosave?.
    it "recusa o arquivo que so esta no cache (file_cache atribuido direto), pelo autosave" do
      cache = novo(Admissions::FormField::FILE).file_cache
      expect(cache).to be_present
      formulario, form_field = campo(Admissions::FormField::STRING)
      gravada = FactoryBot.create(:filled_form_field, filled_form: formulario, form_field: form_field, value: "")
      linha = described_class.find(gravada.id)

      linha.assign_attributes(remove_file: "1")
      linha.file_cache = cache

      expect(linha.changed?).to be(false)
      expect(linha.changed_for_autosave?).to be(true)
      expect(linha).not_to be_valid
      expect(linha.errors.full_messages.join).to include(mensagem)
    end

    it "recusa a coluna alterada sem arquivo em cache" do
      formulario, form_field = campo(Admissions::FormField::STRING)
      linha = described_class.new(filled_form: formulario, form_field: form_field, value: nil)

      linha[:file] = "outro.png"

      expect(linha.file_cache).to be_blank
      expect(linha.will_save_change_to_file?).to be(true)
      expect(linha).not_to be_valid
      expect(linha.errors.full_messages.join).to include(mensagem)
    end
  end
end
