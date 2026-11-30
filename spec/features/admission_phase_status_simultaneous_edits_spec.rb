# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Admission phase status: edições inline simultâneas", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  before(:each) do
    @role_adm = FactoryBot.create(:role_administrador)
    @user = create_confirmed_user([@role_adm])
    @template = create_admission_template("Inscrição", {
      "Foto" => {
        field_type: Admissions::FormField::STUDENT_FIELD,
        configuration: { "field" => "photo" }
      }
    })
    @process = create_closed_admission_process(
      @template, simple_url: "simultaneas-#{SecureRandom.hex(4)}"
    )
    @phase = add_phase(@process, 1)
    @application_a = create_application(@process, name: "Ana", admission_phase: @phase)
    @application_b = create_application(@process, name: "Bia", admission_phase: @phase)
    login_as(@user)
    @photo_field = @template.fields.find_by!(name: "Foto")
  end

  def sample_photo_path
    Rails.root.join("spec", "fixtures", "user.png")
  end

  def visit_candidate_list
    visit admission_applications_path(
      admission_process_id: @process.id, admission_phase_id: @phase.id, simple_view: "1"
    )
  end

  def edit_div_selector(application)
    "#as_admissions__admission_applications-#{application.id}-edit-div"
  end

  def open_override_edit(application)
    row = find("tr", text: application.name)

    within(row) do
      find(".advanced-config").click
      find(".edit-override").click
    end

    expect(page).to have_selector(edit_div_selector(application))
  end

  it "salva a candidatura aberta por último, com upload real, sem perder o dado nem gerar campo fantasma" do
    visit_candidate_list
    open_override_edit(@application_a)
    open_override_edit(@application_b)

    edit_div = find(edit_div_selector(@application_b))

    within(edit_div) do
      check "Habilitar formulário nesta submissão"
      wait_for_ajax

      file_input = find(".webcam-photo input[type='file']", visible: false)

      attach_file(
        file_input[:id],
        sample_photo_path,
        make_visible: true
      )
    end

    form = edit_div.find(:xpath, "./ancestor::form")

    within(form) do
      submit = find(
        "input[type='submit'][value='Atualizar']",
        visible: :all
      )

      submit.click
      wait_for_ajax
    end

    expect(page).to have_no_selector(edit_div_selector(@application_b))

    b_photo_fields = @application_b.filled_form.reload.fields
      .where(form_field_id: @photo_field.id)

    expect(b_photo_fields.count).to eq(1)
    expect(b_photo_fields.first.file).to be_present

    # Nenhuma entrada órfã (sem form_field) foi persistida por engano.
    expect(@application_b.filled_form.fields.where(form_field_id: nil)).to be_empty

    expect(page).to have_selector(edit_div_selector(@application_a))
  end

  # O caminho da #677 de ponta a ponta: B salva com o formulario do candidato
  # desligado enquanto A continua aberta. Sem o conserto, o widget de A vaza
  # para B um par de hidden sem form_field_id, o nested attributes monta um campo
  # orfao, a submissao fica invalida e o render dela estoura em
  # erase_non_filled_file_fields -- a linha nao fecha e nada e salvo.
  it "salva a candidatura aberta por último com o formulário do candidato desligado" do
    visit_candidate_list
    open_override_edit(@application_a)
    open_override_edit(@application_b)

    form = find(edit_div_selector(@application_b)).find(:xpath, "./ancestor::form")
    within(form) do
      find("input[type='submit'][value='Atualizar']", visible: :all).click
    end

    expect(page).to have_no_selector(edit_div_selector(@application_b))
    expect(Admissions::FilledFormField.where(form_field_id: nil)).to be_empty
  end

  # O widget de cada edicao monta os campos da camera so no proprio div. Com o
  # seletor global, o de B montava no div de A um segundo conjunto, com o id
  # de A.
  it "monta o widget de webcam de cada candidatura só no div dela" do
    visit_candidate_list
    open_override_edit(@application_a)
    open_override_edit(@application_b)

    [@application_a, @application_b].each do |application|
      div = find("#{edit_div_selector(application)} .webcam-photo", visible: :all)
      camera_inputs = div.all("[id$='_camera_inputs']", visible: :all)
      expect(camera_inputs.map { |inputs| inputs[:id] }).to eq(["#{div["data-id"]}_camera_inputs"])
    end
  end
  it "habilitar o formulário de uma candidatura não libera o da outra" do
    visit_candidate_list
    open_override_edit(@application_a)
    open_override_edit(@application_b)

    within(edit_div_selector(@application_a)) do
      check "Habilitar formulário nesta submissão"
    end

    filename_a = find("#{edit_div_selector(@application_a)} input[name$='[file_][filename]']", visible: :all)
    filename_b = find("#{edit_div_selector(@application_b)} input[name$='[file_][filename]']", visible: :all)

    expect(filename_a.disabled?).to be false
    expect(filename_b.disabled?).to be true
  end
end
