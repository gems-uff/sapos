# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #791: na edicao da candidatura pela equipe, na lista ou aberta como
# pagina inteira, o formulario que o servidor devolve depois de recusar o envio
# vem desligado ("Habilitar formulario nesta submissao" desmarcado), mesmo que
# quem edita o tivesse ligado. Os campos mostram o que foi digitado; corrigido
# o campo que reprovou e reenviado sem religar, a edicao fecha e o que foi
# digitado no formulario nao e gravado: o campo dentro do <fieldset disabled>
# nao vai no envio, nem o enable_submission.
#
# O servidor recusa pelo e-mail repetido de outra candidatura do mesmo
# processo, que o navegador nao confere. O e-mail fica fora do fieldset.
#
# O controle religa o formulario antes do reenvio e mostra que o cenario monta
# e grava.
RSpec.describe "Edição da candidatura pela equipe: formulário devolvido pela recusa do servidor",
  type: :feature, js: true do
  include AdmissionsScenarioHelpers

  before(:each) do
    login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
    template = create_admission_template("Inscricao", { "Apelido" => Admissions::FormField::STRING })
    @process = create_closed_admission_process(template, simple_url: "devolvido-#{SecureRandom.hex(4)}")
    @phase = add_phase(@process, 1)
    @application = create_application(@process, name: "Ana", email: "ana@example.com", admission_phase: @phase)
    create_application(@process, name: "Bia", email: "bia@example.com", admission_phase: @phase)
  end

  def habilitar_rotulo = "Habilitar formulário nesta submissão"

  def edit_div
    "#as_admissions__admission_applications-#{@application.id}-edit-div"
  end

  def habilitar
    within(edit_div) { check habilitar_rotulo }
  end

  def atualizar
    within(find(edit_div).find(:xpath, "./ancestor::form")) do
      find("input[type='submit'][value='Atualizar']", visible: :all).click
    end
  end

  def apelido_gravado
    @application.reload.filled_form.fields.find { |f| f.form_field.name == "Apelido" }&.value
  end

  # Liga o formulario, digita o Apelido e o e-mail repetido; depois da recusa,
  # corrige o e-mail sem tocar no resto.
  def editar_e_ser_recusado
    expect(page).to have_selector(edit_div)
    habilitar
    within(edit_div) { fill_in "Apelido", with: "Aninha" }
    find("#{edit_div} input[name='record[email]']").set("bia@example.com")
    atualizar
    expect(page).to have_content("Email já existe")
    expect(page).to have_selector(edit_div)
    find("#{edit_div} input[name='record[email]']").set("ana2@example.com")
  end

  shared_examples "reenvio depois da recusa" do
    it "controle: religado o formulário, o reenvio grava o que foi digitado" do
      editar_e_ser_recusado
      habilitar
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(@application.reload.email).to eq "ana2@example.com"
      expect(apelido_gravado).to eq "Aninha"
    end

    it "o formulário devolvido mostra o que foi digitado e continua ligado" do
      editar_e_ser_recusado
      within(edit_div) do
        expect(page).to have_field("Apelido", with: "Aninha", disabled: :all)
        expect(page).to have_checked_field(habilitar_rotulo)
      end
    end

    it "sem religar, o reenvio grava o que a tela mostra" do
      editar_e_ser_recusado
      within(edit_div) { expect(page).to have_field("Apelido", with: "Aninha", disabled: :all) }
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(@application.reload.email).to eq "ana2@example.com"
      expect(apelido_gravado).to eq "Aninha"
    end
  end

  context "na lista" do
    before(:each) do
      visit admission_applications_path(
        admission_process_id: @process.id, admission_phase_id: @phase.id, simple_view: "1"
      )
      within(find("tr", text: "Ana")) do
        find(".advanced-config").click
        find(".edit-override").click
      end
    end

    include_examples "reenvio depois da recusa"
  end

  context "em página inteira" do
    before(:each) do
      visit edit_admission_application_path(@application, override: true)
    end

    include_examples "reenvio depois da recusa"
  end
  context "em página inteira, com formulário compartilhado da fase" do
    before(:each) do
      compartilhado = create_admission_template("Avaliacao da fase", { "Parecer" => Admissions::FormField::STRING })
      @phase.update!(shared_form: compartilhado)
      visit edit_admission_application_path(@application, override: true)
    end

    it "a caixa da fase volta ligada e o reenvio sem religar grava o Parecer" do
      expect(page).to have_selector(edit_div)
      corpo = find("h5", text: "Fase 1 (Compartilhado)").find(:xpath, "following-sibling::*[1]", visible: :all)
      within(corpo) { check habilitar_rotulo }
      within(corpo) { fill_in "Parecer", with: "Bom" }
      find("#{edit_div} input[name='record[email]']").set("bia@example.com")
      atualizar
      expect(page).to have_content("Email já existe")
      find("#{edit_div} input[name='record[email]']").set("ana2@example.com")
      within(corpo) { expect(page).to have_checked_field(habilitar_rotulo) }
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(@application.reload.results.first.filled_form.fields.first.value).to eq "Bom"
    end
  end
end
