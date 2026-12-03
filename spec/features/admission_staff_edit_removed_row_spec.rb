# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: formacao gravada que a equipe remove na edicao administrativa da
# candidatura (cocoon), com o formulario ligado, na lista ou aberta como pagina
# inteira. A linha removida nao participa da validacao, nem pelo obrigatorio em
# branco nem pela data invalida digitada, e a remocao chega ao servidor, pelo
# iframe da lista ou pelo envio que descarrega a pagina.
#
# A linha removida com o formulario desligado, pela caixa ou pela recusa do
# servidor, esta em admission_staff_edit_removed_row_toggle_spec.rb.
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

  # Abre a edicao e liga o formulario.
  def abrir(process, phase)
    if na_lista?
      visit admission_applications_path(
        admission_process_id: process.id, admission_phase_id: phase.id, simple_view: "1"
      )
      within(find("tr", text: @application.name)) do
        find(".advanced-config").click
        find(".edit-override").click
      end
    else
      visit edit_admission_application_path(@application, override: true)
    end
    expect(page).to have_selector(edit_div)
    habilitar
  end

  def atualizar
    if na_lista?
      within(find(edit_div).find(:xpath, "./ancestor::form")) do
        find("input[type='submit'][value='Atualizar']", visible: :all).click
      end
      wait_for_ajax
    else
      find("input[type='submit'][value='Atualizar']").click
    end
  end

  def remover_formacao
    within(edit_div) { click_link I18n.t("admissions.apply.edit.scholarity.remove") }
    # O cocoon marca o _destroy e esconde a linha num timer, depois do clique.
    expect(page).to have_no_css(".scholarity", visible: true)
  end

  # B1 na lista: o envio vai pelo iframe, e a pagina fica.
  context "na lista, com uma formação gravada com a instituição obrigatória em branco" do
    define_method(:na_lista?) { true }

    before(:each) do
      template = template_de_formacao(institution_required: true)
      process = create_closed_admission_process(template, simple_url: "removida-lista-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1)
      @application = create_application(process, name: "Ana", admission_phase: phase)
      gravar_formacao(@application, institution: "")
      abrir(process, phase)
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
    define_method(:na_lista?) { false }

    before(:each) do
      template = template_de_formacao(institution_required: true)
      process = create_closed_admission_process(template, simple_url: "removida-inteira-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1)
      @application = create_application(process, name: "Ana", admission_phase: phase)
      gravar_formacao(@application, institution: "")
      abrir(process, phase)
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

  # B2: data invalida digitada na formacao gravada.
  { "na lista" => true, "em página inteira" => false }.each do |onde, lista|
    context "#{onde}, com uma data inválida digitada na formação gravada" do
      define_method(:na_lista?) { lista }

      before(:each) do
        template = template_de_formacao(institution_required: false)
        process = create_closed_admission_process(template, simple_url: "removida-data-#{SecureRandom.hex(4)}")
        phase = add_phase(process, 1)
        @application = create_application(process, name: "Ana", admission_phase: phase)
        gravar_formacao(@application, institution: "UFF")
        abrir(process, phase)
        within(edit_div) { find("input.scholarity-start_date").set("31/13/2020") }
      end

      it "controle: a data inválida na formação mantida barra o envio" do
        atualizar
        expect_foco_em("input.scholarity-start_date")
        expect(page).to have_selector(edit_div)
        expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be true
      end

      it "a data inválida na formação removida não barra o envio, e o registro some do banco" do
        remover_formacao
        atualizar
        expect(page).to have_no_selector(edit_div)
        expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be false
      end
    end
  end
end
