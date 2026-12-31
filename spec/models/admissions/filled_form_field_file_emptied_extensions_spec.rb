# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# Campo Arquivo com a lista de extensoes esvaziada pela tela (issue #758): ela
# fica gravada como [], e a conferencia do servidor recusa todo arquivo.
RSpec.describe Admissions::FilledFormField, "extensoes do campo Arquivo esvaziadas", type: :model do
  def erros(nome, configuracao)
    template = FactoryBot.create(:form_template)
    campo = FactoryBot.create(:form_field, form_template: template,
      field_type: Admissions::FormField::FILE, configuration: JSON.dump(configuracao))
    formulario = FactoryBot.create(:filled_form, form_template: template)
    caminho = File.join(Dir.tmpdir, "extensao_#{SecureRandom.hex(6)}_#{nome}")
    File.binwrite(caminho, "conteudo")
    preenchido = FactoryBot.build(:filled_form_field, filled_form: formulario, form_field: campo, value: nil,
      file: Rack::Test::UploadedFile.new(caminho, "application/octet-stream", original_filename: nome.dup))
    preenchido.valid?
    preenchido.errors.full_messages
  ensure
    File.delete(caminho) if caminho && File.exist?(caminho)
  end

  it "controle: a lista fixa recusa o que nao esta nela" do
    expect(erros("planilha.xlsx", { "values" => ["pdf"] })).not_to be_empty
    expect(erros("historico.pdf", { "values" => ["pdf"] })).to be_empty
  end

  it "lista esvaziada vale como lista nao configurada", pending: "issue #758" do
    expect(erros("historico.pdf", { "values" => [] })).to be_empty
  end
end
