# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A foto que o candidato envia no formulario de inscricao passa ao aluno no
# mapeamento. O campo do formulario confere so a extensao, e a candidatura antiga
# pode guardar formato que ele ja nao aceita (documentos, outras imagens); na
# passagem valem as listas e o tamanho minimo do envio direto da foto
# (ProfileUploader). O arquivo recusado nao chega ao aluno, o motivo fica na
# observacao que o formulario de mapeamento oferece, e o resto do mapeamento
# segue.
RSpec.describe "Foto da candidatura no mapeamento em aluno", type: :request do
  include AdmissionsScenarioHelpers

  let(:imagem) { File.binread(Rails.root.join("spec", "fixtures", "user.png")) }

  before(:each) do
    template = create_admission_template("Inscricao", {
      "Retrato" => { field_type: Admissions::FormField::STUDENT_FIELD, configuration: { "field" => "photo" } },
    })
    @process = FactoryBot.create(
      :admission_process, form_template: template, simple_url: "foto-mapeamento",
      start_date: Date.current - 1.day, end_date: Date.current + 5.days,
      level: FactoryBot.create(:level), enrollment_status: FactoryBot.create(:enrollment_status)
    )
  end

  # De um arquivo em disco, como o navegador manda: o de zero byte vindo de um
  # StringIO nem e guardado na candidatura.
  def arquivo(nome, tipo, conteudo)
    Tempfile.create("envio", binmode: true) do |origem|
      origem.write(conteudo)
      origem.flush
      Rack::Test::UploadedFile.new(origem.path, tipo, true, original_filename: nome.dup)
    end
  end

  def candidatura_com_foto(nome, tipo, conteudo)
    apply_as_candidate(
      @process, name: "Candidata", email: "candidata@example.com",
      values: { "Retrato" => { file: arquivo(nome, tipo, conteudo) } }
    )
  end

  # A candidatura que guardou o arquivo quando o campo ainda o aceitava.
  def candidatura_antiga_com_foto(nome, tipo, conteudo)
    application = candidatura_com_foto("retrato.png", "image/png", imagem)
    campo = application.filled_form.fields.first
    campo.file = arquivo(nome, tipo, conteudo)
    campo.save!(validate: false)
    application.reload
  end

  def entra_a_secretaria
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)])
  end

  # Os dois passos da tela: o formulario pre-preenchido e a gravacao, com a
  # observacao que o primeiro passo ofereceu.
  def mapeia(application)
    post map_student_form_admission_application_path(application)
    expect(response).to have_http_status(:ok)
    formulario = Nokogiri::HTML(response.body)
    @foto_oferecida = formulario.at_css(".webcam-photo")["data-url"]
    @observacao_oferecida = formulario.at_css('textarea[name="record_student[obs]"]').text.strip

    post map_student_form_create_update_admission_application_path(application), params: {
      do_not_create_enrollment: "1",
      record_student: { name: "Aluna Mapeada", cpf: "cpf-foto-mapeamento", obs: @observacao_oferecida },
    }
    expect(response).to redirect_to(admission_applications_path)
    application.reload.student
  end

  # O erro que a tela do aluno mostra para o mesmo arquivo.
  def recusa_do_envio_direto(nome, tipo, conteudo)
    student = FactoryBot.create(:student)
    patch student_path(student), params: { record: { photo: arquivo(nome, tipo, conteudo) } }
    expect(student.reload.photo_before_type_cast).to be_nil
    erros = Nokogiri::HTML(response.body).css("#errorExplanation li, .errorExplanation li").map { |erro| erro.text.strip }
    expect(erros).not_to be_empty
    erros.first
  end

  {
    "PNG" => ["retrato.png", "image/png", nil],
    "JPEG" => ["retrato.jpg", "image/jpeg", "\xFF\xD8\xFF\xE0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xFF\xD9".b],
    "GIF" => ["retrato.gif", "image/gif", "GIF89a\x01\x00\x01\x00\x00\x00\x00;".b],
  }.each do |caso, (nome, tipo, conteudo)|
    it "leva ao aluno a foto que o envio direto aceita (controle): #{caso}" do
      conteudo ||= imagem
      application = candidatura_com_foto(nome, tipo, conteudo)
      entra_a_secretaria
      direto = FactoryBot.create(:student)
      patch student_path(direto), params: { record: { photo: arquivo(nome, tipo, conteudo) } }
      expect(direto.reload.photo_before_type_cast).to be_present

      student = mapeia(application)

      expect(student.name).to eq("Aluna Mapeada")
      expect(student.photo.read).to eq(conteudo)
      expect(@foto_oferecida).to eq(download_path(student.photo_before_type_cast))
      expect(@observacao_oferecida).to be_empty
    end
  end

  {
    "extensao fora da lista" => ["documento.pdf", "application/pdf", "%PDF-1.4\n"],
    "imagem de outro formato" => ["retrato.webp", "image/webp", "RIFF\x1A\x00\x00\x00WEBPVP8L\x0D\x00\x00\x00/\x00\x00\x00".b],
    "tipo fora da lista, com extensao aceita" => ["documento.png", "application/pdf", "%PDF-1.4\n"],
    "um byte, com extensao fora da lista" => ["um.pdf", "application/pdf", "x"],
    "zero byte, com extensao fora da lista" => ["vazio.pdf", "application/pdf", ""],
    "zero byte, com extensao aceita" => ["vazio.png", "image/png", ""],
  }.each do |caso, (nome, tipo, conteudo)|
    it "mapeia o aluno sem a foto que o envio direto recusa, com o motivo na observacao: #{caso}" do
      aceita_hoje = nome.end_with?(".png")
      application = aceita_hoje ? candidatura_com_foto(nome, tipo, conteudo) : candidatura_antiga_com_foto(nome, tipo, conteudo)
      entra_a_secretaria

      student = mapeia(application)

      expect(student.name).to eq("Aluna Mapeada")
      expect(student.photo_before_type_cast).to be_nil
      expect(@foto_oferecida).to be_empty
      expect(student.obs).to include(
        "Retrato/Foto da candidatura não copiada: #{recusa_do_envio_direto(nome, tipo, conteudo)}"
      )
      # O arquivo continua na candidatura.
      expect(application.reload.filled_form.fields.first.file.read).to eq(conteudo)
    end
  end
end
