# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O campo do formulário de inscrição ligado à foto do aluno confere a extensão
# pela lista geral de arquivos (FilledFormField::DEFAULT_FILE_EXTENSIONS), que
# inclui documento, áudio, vídeo e zip. A foto do aluno só aceita jpg, jpeg, gif
# e png (ProfileUploader), e o candidato não é avisado.
RSpec.describe "Formato da foto do aluno na inscrição", type: :request do
  let(:image) { File.binread(Rails.root.join("spec", "fixtures", "user.png")) }

  before(:each) do
    @template = create_admission_template("Inscricao", {
      "Retrato" => { field_type: Admissions::FormField::STUDENT_FIELD, configuration: { "field" => "photo" } },
    })
    @process = FactoryBot.create(
      :admission_process, form_template: @template, simple_url: "foto-formato",
      start_date: Date.current - 1.day, end_date: Date.current + 5.days
    )
  end

  def apply_with(name, type, content)
    photo = Rack::Test::UploadedFile.new(StringIO.new(content), type, true, original_filename: name.dup)
    post admission_apply_index_path(admission_id: @process.simple_id), params: { record: {
      name: "Candidata", email: "candidata@example.com",
      filled_form_attributes: {
        enable_submission: "1",
        fields_attributes: candidate_fields_attributes(@template, { "Retrato" => { file: photo } }),
      },
    } }
  end

  def errors
    Nokogiri::HTML(response.body).css(".errorExplanation li, #errorExplanation li").map { |item| item.text.squish }
  end

  it "aceita a imagem que serve de foto do aluno (controle)" do
    apply_with("retrato.png", "image/png", image)
    expect(Admissions::AdmissionApplication.count).to eq(1)
  end

  it "recusa, dizendo as extensões aceitas, a que nenhum campo de arquivo aceita (controle)" do
    apply_with("retrato.bmp", "image/bmp", "BM")
    expect(Admissions::AdmissionApplication.count).to eq(0)
    expect(errors.join).to include("Retrato", "png")
  end

  it "recusa, dizendo as extensões aceitas, o arquivo que não serve de foto do aluno",
    pending: "issue #824" do
    apply_with("documento.pdf", "application/pdf", "%PDF-1.4\n")
    expect(Admissions::AdmissionApplication.count).to eq(0)
    expect(errors.join).to include("Retrato", "png")
  end
end
