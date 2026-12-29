# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# As listas do ProfileUploader conferem a extensão e o tipo. O arquivo de zero
# byte não tem conteúdo que denuncie o tipo e vale o declarado: quem o recusa,
# e deixa a foto que o aluno tinha, é o tamanho mínimo.
RSpec.describe "Foto do aluno trocada por arquivo vazio", type: :request do
  let(:image) { File.binread(Rails.root.join("spec", "fixtures", "user.png")) }

  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)])
    @student = FactoryBot.create(:student)
    send_photo("boa.png", "image/png", image)
    expect(stored_photo).to eq(digest(image))
  end

  # De um arquivo em disco, como o navegador manda: o CarrierWave ignora o de
  # zero byte que vem de um StringIO.
  def send_photo(name, type, content)
    Tempfile.create("foto", binmode: true) do |source|
      source.write(content)
      source.flush
      photo = Rack::Test::UploadedFile.new(source.path, type, true, original_filename: name.dup)
      patch student_path(@student), params: { record: { photo: photo } }
    end
  end

  # Pelo resumo, não pelos bytes: a falha esperada do pending imprimiria a
  # imagem inteira no log da suíte.
  def digest(content)
    Digest::SHA256.hexdigest(content.to_s)
  end

  def stored_photo
    digest(Student.find(@student.id).photo.read)
  end

  def errors
    Nokogiri::HTML(response.body).css("#errorExplanation li, .errorExplanation li").map { |item| item.text.squish }
  end

  it "troca a foto por outra imagem (controle)" do
    gif = "GIF89a\x01\x00\x01\x00\x00\x00\x00;".b
    send_photo("nova.gif", "image/gif", gif)
    expect(stored_photo).to eq(digest(gif))
  end

  it "mantém a foto quando o arquivo vazio não tem extensão de imagem (controle)" do
    send_photo("vazio.pdf", "application/pdf", "")
    expect(stored_photo).to eq(digest(image))
    expect(errors.join).to include('Foto não aceita arquivos com a extensão "pdf"')
  end

  it "mantém a foto quando o arquivo vazio tem extensão de imagem" do
    send_photo("vazio.png", "image/png", "")
    expect(stored_photo).to eq(digest(image))
    expect(errors).to eq(["Foto exige um arquivo de pelo menos 1 Byte"])
  end
end
