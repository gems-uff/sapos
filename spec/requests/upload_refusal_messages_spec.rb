# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A mensagem de arquivo recusado e montada pelo CarrierWave a partir das chaves
# errors.messages.*, e a gem so as traz em ingles: sem a traducao no SAPOS, a
# tela mostra "Translation missing". A foto do aluno e o campo cujo uploader tem
# lista de extensao e lista de tipo.
RSpec.describe "Mensagem de arquivo recusado pelo uploader", type: :request do
  let(:imagem) { File.binread(Rails.root.join("spec", "fixtures", "user.png")) }

  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)])
    @student = FactoryBot.create(:student)
  end

  def enviar_foto(nome, tipo, conteudo)
    foto = Rack::Test::UploadedFile.new(StringIO.new(conteudo), tipo, true, original_filename: nome)
    patch student_path(@student), params: { record: { photo: foto } }
  end

  def erros_da_tela
    Nokogiri::HTML(response.body).css("#errorExplanation li, .errorExplanation li").map { |erro| erro.text.strip }
  end

  it "grava a foto valida sem mostrar erro (controle)" do
    enviar_foto("retrato.png", "image/png", imagem)

    expect(erros_da_tela).to be_empty
    expect(@student.reload.photo.file&.filename).to eq("retrato.png")
  end

  it "diz em portugues qual extensao foi recusada e quais sao aceitas" do
    enviar_foto("anotacao.txt", "text/plain", "texto simples")

    expect(erros_da_tela.join("\n")).not_to match(/translation missing/i)
    expect(erros_da_tela).to include(
      'Foto não aceita arquivos com a extensão "txt"; extensões aceitas: jpg, jpeg, gif, png'
    )
    expect(@student.reload.photo_before_type_cast).to be_nil
  end

  it "diz em portugues qual tipo foi recusado e quais sao aceitos" do
    enviar_foto("documento.png", "application/pdf", "%PDF-1.4\n")

    expect(erros_da_tela.join("\n")).not_to match(/translation missing/i)
    expect(erros_da_tela).to include(
      "Foto não aceita arquivos do tipo application/pdf; tipos aceitos: image/jpeg, image/gif, image/png"
    )
    expect(@student.reload.photo_before_type_cast).to be_nil
  end

  # Os menores arquivos que a gem reconhece pelo conteudo como de cada formato.
  {
    "JPEG, extensao jpg" => ["retrato.jpg", "image/jpeg", "\xFF\xD8\xFF\xE0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xFF\xD9".b],
    "JPEG, extensao jpeg" => ["retrato.jpeg", "image/jpeg", "\xFF\xD8\xFF\xE0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xFF\xD9".b],
    "GIF" => ["retrato.gif", "image/gif", "GIF89a\x01\x00\x01\x00\x00\x00\x00;".b],
  }.each do |caso, (nome, tipo, conteudo)|
    it "grava a foto de cada tipo aceito (controle): #{caso}" do
      enviar_foto(nome, tipo, conteudo)

      expect(erros_da_tela).to be_empty
      expect(@student.reload.photo.file&.filename).to eq(nome)
      expect(@student.photo.read).to eq(conteudo)
    end
  end

  it "recusa imagem de outro formato mesmo com extensao aceita" do
    webp = "RIFF\x1A\x00\x00\x00WEBPVP8L\x0D\x00\x00\x00/\x00\x00\x00".b

    enviar_foto("retrato.png", "image/png", webp)

    expect(erros_da_tela).to include(
      "Foto não aceita arquivos do tipo image/webp; tipos aceitos: image/jpeg, image/gif, image/png"
    )
    expect(@student.reload.photo_before_type_cast).to be_nil
  end
end
