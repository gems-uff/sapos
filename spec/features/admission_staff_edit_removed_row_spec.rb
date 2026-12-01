# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: formacao gravada que a equipe remove na edicao administrativa da
# candidatura (cocoon), na lista ou aberta como pagina inteira. A linha
# removida nao participa da validacao e a remocao chega ao servidor, pelo
# iframe da lista ou pelo envio que descarrega a pagina. Em pagina inteira, a
# linha segue escondida quando o servidor recusa o envio por outro campo: a
# recusa recarrega a pagina, a linha volta marcada como removida (.destroyed),
# e o cocoon a esconde no carregamento.
#
# O formulario que a recusa devolve vem desligado ("Habilitar formulario nesta
# submissao" desmarcado), como toda edicao administrativa que abre.
RSpec.describe "Edição da candidatura pela equipe: linha removida", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  before(:each) do
    login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
  end

  def edit_div
    "#as_admissions__admission_applications-#{@application.id}-edit-div"
  end

  def template_de_formacao(institution_required:)
    template = FactoryBot.create(:form_template, name: "Inscricao")
    @campo = FactoryBot.create(
      :form_field, form_template: template, name: "Formacao",
      field_type: Admissions::FormField::SCHOLARITY,
      configuration: {
        values: ["Graduação"], statuses: ["Completo"], scholarity_institution_required: institution_required
      }.to_json
    )
    template
  end

  def gravar_formacao(application, institution:)
    preenchido = FactoryBot.create(:filled_form_field, filled_form: application.filled_form,
      form_field: @campo, value: nil)
    @formacao = FactoryBot.create(:filled_form_field_scholarity, filled_form_field: preenchido,
      level: "Graduação", institution: institution, location: "Niteroi, RJ")
  end

  def habilitar
    within(edit_div) { check "Habilitar formulário nesta submissão" }
  end

  def remover_formacao
    within(edit_div) { click_link I18n.t("admissions.apply.edit.scholarity.remove") }
    # O cocoon marca o _destroy e esconde a linha num timer, depois do clique.
    expect(page).to have_no_css(".scholarity", visible: true)
  end

  # B1 na lista: o envio vai pelo iframe, e a pagina fica.
  context "na lista, com uma formação gravada com a instituição obrigatória em branco" do
    before(:each) do
      template = template_de_formacao(institution_required: true)
      process = create_closed_admission_process(template, simple_url: "removida-lista-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1)
      @application = create_application(process, name: "Ana", admission_phase: phase)
      gravar_formacao(@application, institution: "")
      visit admission_applications_path(
        admission_process_id: process.id, admission_phase_id: phase.id, simple_view: "1"
      )
      within(find("tr", text: @application.name)) do
        find(".advanced-config").click
        find(".edit-override").click
      end
      expect(page).to have_selector(edit_div)
      habilitar
    end

    def atualizar
      within(find(edit_div).find(:xpath, "./ancestor::form")) do
        find("input[type='submit'][value='Atualizar']", visible: :all).click
      end
      wait_for_ajax
    end

    it "controle: a formação mantida barra o envio na instituição em branco" do
      atualizar
      expect_foco_em("input.scholarity-institution")
      expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be true
    end

    it "a formação removida não barra o envio, e o registro some do banco" do
      remover_formacao
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be false
    end
  end

  # B1 na edicao aberta como pagina inteira: o envio descarrega a pagina.
  context "em página inteira, com uma formação gravada com a instituição obrigatória em branco" do
    before(:each) do
      template = template_de_formacao(institution_required: true)
      process = create_closed_admission_process(template, simple_url: "removida-inteira-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1)
      @application = create_application(process, name: "Ana", admission_phase: phase)
      gravar_formacao(@application, institution: "")
      visit edit_admission_application_path(@application, override: true)
      expect(page).to have_selector(edit_div)
      habilitar
    end

    def atualizar
      find("input[type='submit'][value='Atualizar']").click
    end

    it "controle: a formação mantida barra o envio na instituição em branco" do
      atualizar
      expect_foco_em("input.scholarity-institution")
      expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be true
    end

    it "a formação removida não barra o envio, e o registro some do banco" do
      remover_formacao
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be false
    end
  end

  # B5 na edicao aberta como pagina inteira. O servidor recusa pelo e-mail
  # repetido de outra candidatura do mesmo processo, que o navegador nao
  # confere.
  context "em página inteira, com o envio recusado no servidor por outro campo" do
    before(:each) do
      template = template_de_formacao(institution_required: false)
      process = create_closed_admission_process(template, simple_url: "removida-recusa-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1)
      @application = create_application(process, name: "Ana", email: "ana@example.com", admission_phase: phase)
      create_application(process, name: "Bia", email: "bia@example.com", admission_phase: phase)
      gravar_formacao(@application, institution: "UFF")
      visit edit_admission_application_path(@application, override: true)
      expect(page).to have_selector(edit_div)
      habilitar
      find("#{edit_div} input[name='record[email]']").set("bia@example.com")
    end

    def atualizar
      find("input[type='submit'][value='Atualizar']").click
    end

    def expect_recusado
      expect(page).to have_content("Email já existe")
      expect(page).to have_selector(edit_div)
    end

    it "controle: com a formação mantida, a recusa devolve a formação na tela" do
      atualizar
      expect_recusado
      expect(page).to have_css(".scholarity", visible: true)
    end

    it "a formação removida segue escondida depois da recusa" do
      remover_formacao
      atualizar
      expect_recusado
      expect(page).to have_css(".scholarity", visible: :all)
      expect(page).to have_no_css(".scholarity", visible: true)
    end

    it "corrigido o e-mail e religado o formulário, o reenvio segue e a formação some do banco" do
      remover_formacao
      atualizar
      expect_recusado
      expect(page).to have_no_css(".scholarity", visible: true)
      find("#{edit_div} input[name='record[email]']").set("ana2@example.com")
      habilitar
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(@application.reload.email).to eq "ana2@example.com"
      expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be false
    end
  end
end
