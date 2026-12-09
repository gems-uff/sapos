# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Na edicao administrativa da candidatura (override), o formulario do candidato
# nasce desligado. Desligar alcanca os controles de formulario, mas nao o link
# "Remover arquivo" do campo de arquivo: o clique poe true no hidden
# remove_file, que fica desabilitado e nao vai -- ate o administrador marcar
# "Habilitar formulario nesta submissao" para mexer em outra coisa. Ai o
# arquivo do candidato e apagado sem ele ter pedido nesta submissao (#788).
RSpec.describe "Candidatura: Remover arquivo com o formulario do candidato desligado",
               type: :feature, js: true do
  include AdmissionsScenarioHelpers

  before(:each) do
    login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
    @template = create_admission_template("Inscricao", {
      "Comprovante" => Admissions::FormField::FILE
    })
    @process = create_closed_admission_process(
      @template, simple_url: "remover-arquivo-#{SecureRandom.hex(4)}"
    )
    @phase = add_phase(@process, 1)
    @application = create_application(
      @process, name: "Ana", admission_phase: @phase,
      fields: { "Comprovante" => {
        file: Rack::Test::UploadedFile.new(Rails.root.join("spec", "fixtures", "user.png"))
      } }
    )
    expect(arquivo_gravado?).to be true
  end

  def arquivo_gravado?
    @application.filled_form.reload.fields.first.file.present?
  end

  def edit_div
    "#as_admissions__admission_applications-#{@application.id}-edit-div"
  end

  def abrir_edicao
    visit admission_applications_path(
      admission_process_id: @process.id, admission_phase_id: @phase.id, simple_view: "1"
    )
    within(find("tr", text: @application.name)) do
      find(".advanced-config").click
      find(".edit-override").click
    end
    expect(page).to have_selector(edit_div)
  end

  def habilitar
    within(edit_div) { check "Habilitar formulário nesta submissão" }
  end

  def atualizar
    form = find(edit_div).find(:xpath, "./ancestor::form")
    within(form) { find("input[type='submit'][value='Atualizar']", visible: :all).click }
    expect(page).to have_no_selector(edit_div)
  end

  def clicar_remover
    within(edit_div) { find(:link, "Remover arquivo").click }
  end

  it "mantem o arquivo ao habilitar o formulario e atualizar (controle)" do
    abrir_edicao
    habilitar
    atualizar
    expect(arquivo_gravado?).to be true
  end

  it "apaga o arquivo pelo Remover quando o formulario esta habilitado (controle)" do
    abrir_edicao
    habilitar
    clicar_remover
    atualizar
    expect(arquivo_gravado?).to be false
  end

  it "nao troca o link pelo seletor ao clicar Remover com o formulario desligado" do
    abrir_edicao
    clicar_remover
    # Com o clique barrado, o link continua na tela e o seletor continua escondido.
    expect(page).to have_selector("#{edit_div} a", text: "Remover arquivo", visible: true)
    expect(page).to have_no_selector("#{edit_div} input[type=file]", visible: true)
  end

  it "nao apaga o arquivo pelo Remover clicado com o formulario desligado" do
    abrir_edicao
    clicar_remover
    habilitar
    atualizar
    expect(arquivo_gravado?).to be true
  end
end
