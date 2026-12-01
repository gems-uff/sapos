# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: sequencias na edicao da candidatura pela equipe que combinam a
# caixa "Habilitar formulario nesta submissao" com outras coisas: o envio
# barrado pelo navegador, a recusa do servidor com varias linhas removidas
# (formacoes e pedido de carta) e a formacao acrescentada na tela e removida.
# Cada uma confere a regra "linha marcada para remocao fica escondida se, e so
# se, a remocao vai no envio" e o que o banco grava no fim.
#
# A regra caso a caso esta em admission_staff_edit_removed_row_toggle_spec.rb;
# a linha removida com o formulario ligado, sem mexer na caixa, em
# admission_staff_edit_removed_row_spec.rb.
RSpec.describe "Edição da candidatura pela equipe: sequências com a linha removida e o Habilitar",
  type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  before(:each) do
    login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
  end

  def edit_div
    "#as_admissions__admission_applications-#{@application.id}-edit-div"
  end

  def template_de_formacao
    template = FactoryBot.create(:form_template, name: "Inscricao")
    @campo = FactoryBot.create(
      :form_field, form_template: template, name: "Formacao", order: 1,
      field_type: Admissions::FormField::SCHOLARITY,
      configuration: { values: ["Graduação"], statuses: ["Completo"] }.to_json
    )
    FactoryBot.create(:form_field, form_template: template, name: "Apelido", order: 2,
      field_type: Admissions::FormField::STRING, configuration: { required: true }.to_json)
    template
  end

  def gravar_formacoes(application, *institutions)
    preenchido = FactoryBot.create(:filled_form_field, filled_form: application.filled_form,
      form_field: @campo, value: nil)
    institutions.map do |institution|
      FactoryBot.create(:filled_form_field_scholarity, filled_form_field: preenchido,
        level: "Graduação", institution: institution, location: "Niteroi, RJ")
    end
  end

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
  end

  def atualizar
    if na_lista?
      within(find(edit_div).find(:xpath, "./ancestor::form")) do
        find("input[type='submit'][value='Atualizar']", visible: :all).click
      end
    else
      find("input[type='submit'][value='Atualizar']").click
    end
  end

  # A primeira caixa da edicao e a da inscricao (a carta tem a sua).
  def caixa_da_inscricao = find("#{edit_div} .filled-form-toggle", match: :first)
  def ligar = caixa_da_inscricao.check
  def desligar = caixa_da_inscricao.uncheck

  # O servidor recusa pelo e-mail repetido de outra candidatura do mesmo
  # processo, que o navegador nao confere.
  def recusar
    find("#{edit_div} input[name='record[email]']").set("bia@example.com")
    atualizar
    expect(page).to have_content("Email já existe")
    expect(page).to have_selector(edit_div)
  end

  # Reenvio com o e-mail corrigido: a edicao fecha, e o e-mail novo gravado
  # prova que o envio foi aceito.
  def reenviar
    find("#{edit_div} input[name='record[email]']").set("ana2@example.com")
    atualizar
    expect(page).to have_no_selector(edit_div)
    expect(@application.reload.email).to eq "ana2@example.com"
  end

  def formacao(institution)
    ".//ol[contains(concat(' ', normalize-space(@class), ' '), ' scholarity ')]" \
      "[.//input[@value=#{institution.to_json}]]"
  end

  def expect_visivel(institution)
    within(edit_div) { expect(page).to have_xpath(formacao(institution), visible: true) }
  end

  def expect_escondida(institution)
    within(edit_div) do
      expect(page).to have_xpath(formacao(institution), visible: :all)
      expect(page).to have_no_xpath(formacao(institution), visible: true)
    end
  end

  def remover(institution)
    within(edit_div) do
      within(:xpath, formacao(institution)) { click_link I18n.t("admissions.apply.edit.scholarity.remove") }
    end
    # O cocoon marca o _destroy e esconde a linha num timer, depois do clique.
    expect_escondida(institution)
  end

  def pedido = "#{edit_div} .letter_request"

  def existe?(registro) = registro.class.exists?(registro.id)

  { "na lista" => true, "em página inteira" => false }.each do |onde, lista|
    context "#{onde}, com três formações e um pedido de carta gravados" do
      define_method(:na_lista?) { lista }

      def preparar(apelido:)
        letter_template = FactoryBot.create(
          :form_template, name: "Carta", template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
        )
        process = create_closed_admission_process(template_de_formacao,
          simple_url: "sequencias-#{SecureRandom.hex(4)}", letter_template:, min_letters: 0, max_letters: 3)
        phase = add_phase(process, 1)
        fields = apelido ? { "Apelido" => apelido } : {}
        @application = create_application(process, name: "Ana", email: "ana@example.com",
          admission_phase: phase, fields:)
        create_application(process, name: "Bia", email: "bia@example.com", admission_phase: phase)
        @uff, @ufrj, @puc = gravar_formacoes(@application, "UFF", "UFRJ", "PUC")
        @carta = FactoryBot.create(:letter_request, admission_application: @application, name: "Recomendador",
          email: "recomendador@example.com")
        abrir(process, phase)
        ligar
      end

      # B4 com a caixa: envio barrado pelo navegador (Apelido em branco) com a
      # linha removida, e depois desliga e religa.
      it "controle: sem remover, o envio para no Apelido em branco" do
        preparar(apelido: nil)
        atualizar
        expect_foco_no_campo("Apelido")
        expect_visivel("UFF")
      end

      it "barrado no Apelido, a removida segue escondida; desligar mostra, religar esconde; o envio a apaga" do
        preparar(apelido: nil)
        remover("UFF")
        atualizar
        expect_foco_no_campo("Apelido")
        expect_escondida("UFF")
        desligar
        expect_visivel("UFF")
        ligar
        expect_escondida("UFF")
        within(edit_div) { fill_in "Apelido", with: "Aninha" }
        atualizar
        expect(page).to have_no_selector(edit_div)
        expect(existe?(@uff)).to be false
        expect(existe?(@ufrj)).to be true
        expect(existe?(@puc)).to be true
      end

      it "controle: sem remover, a recusa devolve as formações e o pedido visíveis" do
        preparar(apelido: "Aninha")
        recusar
        %w[UFF UFRJ PUC].each { |i| expect_visivel(i) }
        expect(page).to have_css(pedido, visible: true)
      end

      it "recusa com duas formações e o pedido removidos: liga, desliga, liga e reenvia" do
        preparar(apelido: "Aninha")
        remover("UFF")
        remover("PUC")
        within(edit_div) { find(".remove-letter a").click }
        expect(page).to have_no_css(pedido, visible: true)
        recusar
        expect_visivel("UFF")
        expect_visivel("PUC")
        expect_visivel("UFRJ")
        expect(page).to have_no_css(pedido, visible: true)
        ligar
        expect_escondida("UFF")
        expect_escondida("PUC")
        expect_visivel("UFRJ")
        expect(page).to have_no_css(pedido, visible: true)
        desligar
        expect_visivel("UFF")
        expect_visivel("PUC")
        expect(page).to have_no_css(pedido, visible: true)
        ligar
        reenviar
        expect(existe?(@uff)).to be false
        expect(existe?(@puc)).to be false
        expect(existe?(@ufrj)).to be true
        expect(existe?(@carta)).to be false
      end

      it "formação acrescentada na tela e removida não reaparece com a caixa, e não grava nada" do
        preparar(apelido: "Aninha")
        within(edit_div) { click_link I18n.t("admissions.apply.edit.scholarity.add") }
        within(edit_div) { expect(page).to have_css(".scholarity", visible: true, count: 4) }
        nova = all("#{edit_div} .scholarity", visible: true).last
        within(nova) { find("input.scholarity-institution").set("NOVA") }
        within(nova) { click_link I18n.t("admissions.apply.edit.scholarity.remove") }
        within(edit_div) { expect(page).to have_css(".scholarity", visible: true, count: 3) }
        desligar
        within(edit_div) { expect(page).to have_css(".scholarity", visible: true, count: 3) }
        ligar
        within(edit_div) { expect(page).to have_css(".scholarity", visible: true, count: 3) }
        atualizar
        expect(page).to have_no_selector(edit_div)
        expect(Admissions::FilledFormFieldScholarity.where(institution: "NOVA")).to be_empty
        expect(existe?(@uff)).to be true
      end
    end
  end
end
