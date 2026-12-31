# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O campo do formulário de inscrição ligado à foto do aluno aceita só o que serve
# de foto no cadastro do aluno (ProfileUploader): as extensões que a configuração
# do campo e a foto têm em comum ou, sem nenhuma em comum, todas as da foto. O jpg
# vale sempre, porque é o formato da webcam. A mensagem mostra só o que vale. O
# arquivo gravado antes não é conferido de novo. A conferência do navegador, pela
# mesma lista, está em spec/features/admission_apply_validation_messages_spec.rb.
RSpec.describe "Formato da foto do aluno na inscrição", type: :request do
  let(:image) { File.binread(Rails.root.join("spec", "fixtures", "user.png")) }

  before(:each) do
    @template = create_admission_template("Inscricao", {
      "Retrato" => { field_type: Admissions::FormField::STUDENT_FIELD, configuration: { "field" => "photo" } },
    })
    @process = FactoryBot.create(
      :admission_process, form_template: @template, simple_url: "foto-formato",
      start_date: Date.current - 1.day, end_date: Date.current + 5.days, edit_date: Date.current + 5.days
    )
  end

  def upload(name, type, content)
    Rack::Test::UploadedFile.new(StringIO.new(content), type, true, original_filename: name.dup)
  end

  def apply_with(name, type, content)
    post admission_apply_index_path(admission_id: @process.simple_id), params: { record: {
      name: "Candidata", email: "candidata@example.com",
      filled_form_attributes: {
        enable_submission: "1",
        fields_attributes: candidate_fields_attributes(@template, { "Retrato" => { file: upload(name, type, content) } }),
      },
    } }
  end

  # A edição pelo candidato: a foto e outra resposta do mesmo formulário.
  def edit_with(photo, contact: "Contato de antes")
    put admission_apply_path(admission_id: @process.simple_id, id: @application.token), params: { record: {
      filled_form_attributes: {
        id: @application.filled_form.id, enable_submission: "1",
        fields_attributes: {
          "0" => { id: @field.id, form_field_id: @field.form_field_id }.merge(photo),
          "1" => { id: @contact.id, form_field_id: @contact.form_field_id, value: contact },
        },
      },
    } }
  end

  def configure(values)
    @template.fields.first.update!(configuration: { "field" => "photo", "values" => values }.to_json)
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

  it "recusa, dizendo as extensões aceitas, o arquivo que não serve de foto do aluno" do
    apply_with("documento.pdf", "application/pdf", "%PDF-1.4\n")
    expect(Admissions::AdmissionApplication.count).to eq(0)
    expect(errors.join).to include("Retrato", "png")
  end

  photo_list = ".jpg, .jpeg, .gif, .png"
  {
    "sem extensões configuradas" => [nil, photo_list, %w[jpg jpeg gif png PNG], %w[pdf webp heic]],
    "com a lista vazia" => [[], photo_list, %w[jpg png], %w[pdf]],
    "com extensões em comum" => [[".pdf", ".PNG"], ".png, .jpg", %w[png jpg], %w[pdf gif jpeg]],
    "com extensão escrita sem o ponto" => [["gif"], ".gif, .jpg", %w[gif jpg], %w[png]],
    "sem nenhuma em comum" => [[".pdf", ".webp"], photo_list, %w[jpg jpeg gif png], %w[pdf webp]],
  }.each do |situation, (values, offered, accepted, refused)|
    context "no campo #{situation}" do
      before(:each) { configure(values) if values }

      accepted.each do |extension|
        it "aceita #{extension}" do
          apply_with("retrato.#{extension}", "image/png", image)
          expect(Admissions::AdmissionApplication.count).to eq(1)
        end
      end

      refused.each do |extension|
        it "recusa #{extension} e oferece #{offered}" do
          apply_with("retrato.#{extension}", "application/octet-stream", "x")
          expect(Admissions::AdmissionApplication.count).to eq(0)
          expect(errors).to include("Retrato possui extensão inválida. Opções permitidas: #{offered}")
        end
      end
    end
  end

  describe "a foto gravada em formato que o campo não aceita mais" do
    # A inscrição gravada quando o campo ainda aceitava o arquivo.
    before(:each) do
      FactoryBot.create(:form_field, form_template: @template, name: "Contato", order: 9,
        field_type: Admissions::FormField::STRING, configuration: "{}")
      apply_with("retrato.png", "image/png", image)
      @application = Admissions::AdmissionApplication.last
      @field, @contact = @application.filled_form.fields.sort_by { |field| field.form_field.order }
      @field.file = { base64_contents: Base64.strict_encode64("RIFF"), filename: "retrato.webp" }
      @field.save!(validate: false)
    end

    # O estado do campo, sem depender de a gravação da inscrição validar a linha
    # que não mudou.
    it "segue válida" do
      expect(@field.reload).to be_valid
    end

    it "não impede salvar a inscrição e continua gravada" do
      edit_with({ remove_file: "false" }, contact: "Contato novo")
      expect(@contact.reload.value).to eq("Contato novo")
      expect(@field.reload.file.read).to eq("RIFF")
    end

    it "pode ser removida" do
      edit_with({ remove_file: "true" })
      expect(@field.reload.file_before_type_cast).to be_nil
    end

    it "só dá lugar a uma que sirva" do
      edit_with({ file: upload("outra.webp", "image/webp", "outra") })
      expect(errors.join).to include("Retrato", photo_list)
      expect(@field.reload.file.read).to eq("RIFF")

      edit_with({ file: upload("retrato.png", "image/png", image) })
      expect(@field.reload.file.read).to eq(image)
    end
  end
end
