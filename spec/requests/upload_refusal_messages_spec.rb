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
    # A lista de tipos do ProfileUploader e uma expressao regular, e a gem a
    # imprime como tal; o exemplo so cobra que ela apareca.
    expect(erros_da_tela).to include(
      a_string_matching(%r{\AFoto não aceita arquivos do tipo application/pdf; tipos aceitos: .*image})
    )
    expect(@student.reload.photo_before_type_cast).to be_nil
  end
end
