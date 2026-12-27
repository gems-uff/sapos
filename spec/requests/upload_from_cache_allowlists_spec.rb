# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Quando um formulario com arquivo volta com erro, o CarrierWave guarda o
# arquivo no cache e a tela leva o nome dele num campo escondido
# (<campo>_cache), para o usuario nao o escolher de novo. O arquivo retomado
# por esse nome passa pelas mesmas listas de extensao e de tipo do uploader que
# o arquivo enviado direto.
#
# A foto do aluno e o campo cujo uploader tem as duas listas; o arquivo chega ao
# cache por um formulario que volta com erro.
RSpec.describe "Arquivo retomado do cache passa pelas listas do uploader", type: :request do
  let(:imagem) { File.binread(Rails.root.join("spec", "fixtures", "user.png")) }

  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)])
    @student = FactoryBot.create(:student)
  end

  def arquivo(nome, tipo, conteudo)
    Rack::Test::UploadedFile.new(StringIO.new(conteudo), tipo, true, original_filename: nome)
  end

  # Sem o nome, que e obrigatorio, a configuracao nao e gravada e o formulario
  # volta com o arquivo no cache.
  def nome_no_cache(enviado)
    expect {
      post report_configurations_path, params: { record: { name: "", image: enviado } }
    }.not_to change(ReportConfiguration, :count)

    campo = Nokogiri::HTML(response.body).at_css('input[name="record[image_cache]"]')
    expect(campo["value"]).to be_present
    campo["value"]
  end

  def alterar_aluno(**record)
    patch student_path(@student), params: { record: record }
  end

  def erros_da_tela
    Nokogiri::HTML(response.body).css("#errorExplanation li, .errorExplanation li").map { |erro| erro.text.strip }
  end

  it "grava a foto quando o arquivo do cache e uma imagem (controle)" do
    alterar_aluno(photo_cache: nome_no_cache(arquivo("retrato.png", "image/png", imagem)))

    expect(@student.reload.photo.file&.filename).to eq("retrato.png")
    expect(@student.photo.read).to eq(imagem)
  end

  {
    "extensao fora da lista" => ["anotacao.txt", "text/plain", "texto simples"],
    "tipo fora da lista, com extensao aceita" => ["documento.png", "application/pdf", "%PDF-1.4\n"],
  }.each do |caso, (nome, tipo, conteudo)|
    it "recusa o arquivo do cache como recusa o envio direto: #{caso}" do
      alterar_aluno(photo: arquivo(nome, tipo, conteudo))
      erros_do_envio_direto = erros_da_tela
      expect(erros_do_envio_direto).not_to be_empty
      expect(@student.reload.photo_before_type_cast).to be_nil

      alterar_aluno(photo_cache: nome_no_cache(arquivo(nome, tipo, conteudo)))

      expect(@student.reload.photo_before_type_cast).to be_nil
      expect(erros_da_tela).to eq(erros_do_envio_direto)
    end
  end
end
