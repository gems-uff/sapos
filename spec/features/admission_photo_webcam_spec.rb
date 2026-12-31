# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# No campo da foto do aluno, o candidato escolhe um arquivo ou tira a foto pela
# câmera, e alterna entre os dois pelos links "Webcam" e "Arquivo". Vale só o que
# está à vista: o que ficou no lado escondido não vai no envio nem o impede, já
# que a mensagem sairia num campo que ninguém vê. A câmera é simulada: a foto é
# um JPEG fixo.
RSpec.describe "Foto da inscrição: arquivo ou câmera", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  let(:camera_photo) { "\xFF\xD8\xFF\xE0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xFF\xD9".b }
  let(:png) { Rails.root.join("spec/fixtures/user.png").to_s }
  let(:pdf) do
    @pdf = Tempfile.new(["documento", ".pdf"])
    @pdf.write("%PDF-1.4\n")
    @pdf.close
    @pdf.path
  end

  def open_form(configuration = {})
    template = create_admission_template("Inscricao", {
      "Retrato" => {
        field_type: Admissions::FormField::STUDENT_FIELD, configuration: { "field" => "photo" }.merge(configuration)
      },
    })
    process = FactoryBot.create(
      :admission_process, form_template: template, simple_url: "foto-camera",
      start_date: Date.current - 1.day, end_date: Date.current + 5.days, edit_date: Date.current + 5.days
    )
    @application = create_application(process, name: "Candidata")
    visit edit_admission_apply_path(admission_id: process.simple_id, id: @application.token)
    page.execute_script(<<~JS)
      Webcam.attach = function() {};
      Webcam.reset = function() {};
      Webcam.snap = function(callback) { callback("data:image/jpeg;base64,#{Base64.strict_encode64(camera_photo)}"); };
    JS
  end

  def choose_file(path)
    find(".webcam-photo input[type=file]").attach_file(path)
  end

  def take_photo
    click_link "Webcam"
    click_link "Tirar foto"
  end

  def submit
    find("#submit").click
  end

  def stored_photo
    @application.reload.filled_form.fields.first.file.read
  end

  def saved
    expect(page).to have_content("Inscrição editada com sucesso")
  end

  def refused_by_the_browser
    message = find(".webcam-photo input[type=file]").evaluate_script("this.validationMessage")
    expect(message).to include("Retrato possui extensão inválida")
    expect(page).to have_selector("#submit")
  end

  { "sem extensões configuradas" => {}, "com extensões configuradas" => { "values" => [".png"] } }.each do |situation, configuration|
    context "no campo #{situation}" do
      before(:each) { open_form(configuration) }

      it "grava a foto da câmera (controle)" do
        take_photo
        submit
        saved
        expect(stored_photo).to eq(camera_photo)
      end

      it "grava a foto da câmera depois de um PDF escolhido" do
        choose_file(pdf)
        take_photo
        submit
        saved
        expect(stored_photo).to eq(camera_photo)
      end

      it "grava a foto da câmera depois de o PDF ser recusado" do
        choose_file(pdf)
        submit
        refused_by_the_browser
        take_photo
        submit
        saved
        expect(stored_photo).to eq(camera_photo)
      end

      it "grava o PNG escolhido depois da foto da câmera" do
        take_photo
        click_link "Arquivo"
        choose_file(png)
        submit
        saved
        expect(stored_photo).to eq(File.binread(png))
      end

      it "recusa, com a mensagem à vista, o PDF que volta com o campo de arquivo" do
        choose_file(pdf)
        take_photo
        click_link "Arquivo"
        submit
        refused_by_the_browser
      end
    end
  end

  it "mostra só a prévia do que vai no envio" do
    open_form
    choose_file(png)
    expect(page).to have_selector(".previewimage img")
    take_photo
    expect(page).to have_no_selector(".previewimage img")
    expect(page).to have_selector(".previewwebcamimage img")
    click_link "Arquivo"
    expect(page).to have_selector(".previewimage img")
    expect(page).to have_no_selector(".previewwebcamimage img")
  end

  # O campo de arquivo é o obrigatório, e fica vazio e escondido com a câmera.
  context "no campo obrigatório" do
    before(:each) { open_form("required" => true) }

    it "grava a foto da câmera sem arquivo escolhido" do
      take_photo
      submit
      saved
      expect(stored_photo).to eq(camera_photo)
    end

    it "diz que falta a foto quando a câmera está aberta e ninguém a tirou" do
      click_link "Webcam"
      submit
      expect(page).to have_content("Retrato não pode ficar em branco")
    end
  end
end
