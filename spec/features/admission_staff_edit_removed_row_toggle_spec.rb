# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: na edicao da candidatura pela equipe, linha marcada para remocao
# (formacao, pedido de carta) fica escondida se, e so se, a remocao dela vai no
# envio. Nao vai quando a linha esta num formulario desligado ("Habilitar
# formulario nesta submissao" desmarcado, <fieldset disabled>): ai a linha
# aparece, porque o registro fica no banco. A regra e conferida quando a edicao
# chega (pagina inteira, insercao na lista, inclusive a edicao que o servidor
# devolve depois de recusar o envio) e a cada mudanca da caixa.
#
# O servidor recusa pelo e-mail repetido de outra candidatura do mesmo
# processo, que o navegador nao confere. O formulario que a recusa devolve vem
# desligado, como toda edicao administrativa que abre.
#
# A linha removida com o formulario ligado (validacao e envio) esta em
# admission_staff_edit_removed_row_spec.rb; as sequencias que combinam a caixa
# com o envio barrado, com a recusa de varias linhas ou com a linha
# acrescentada na tela, em admission_staff_edit_removed_row_sequences_spec.rb.
RSpec.describe "Edição da candidatura pela equipe: linha removida e o Habilitar", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  before(:each) do
    login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
  end

  def habilitar_rotulo = "Habilitar formulário nesta submissão"

  def edit_div(application = @application)
    "#as_admissions__admission_applications-#{application.id}-edit-div"
  end

  def campo_de_formacao(template, name)
    FactoryBot.create(
      :form_field, form_template: template, name:, order: 1,
      field_type: Admissions::FormField::SCHOLARITY,
      configuration: { values: ["Graduação"], statuses: ["Completo"] }.to_json
    )
  end

  def template_de_formacao
    template = FactoryBot.create(:form_template, name: "Inscricao")
    @campo = campo_de_formacao(template, "Formacao")
    template
  end

  def gravar_formacoes(application, *institutions)
    gravar_formacoes_em(application.filled_form, @campo, *institutions)
  end

  def gravar_formacoes_em(filled_form, campo, *institutions)
    preenchido = FactoryBot.create(:filled_form_field, filled_form:, form_field: campo, value: nil)
    institutions.map do |institution|
      FactoryBot.create(:filled_form_field_scholarity, filled_form_field: preenchido,
        level: "Graduação", institution: institution, location: "Niteroi, RJ")
    end
  end

  def abrir_na_lista(application)
    within(find("tr", text: application.name)) do
      find(".advanced-config").click
      find(".edit-override").click
    end
    expect(page).to have_selector(edit_div(application))
  end

  def abrir(process, phase)
    if na_lista?
      visit admission_applications_path(
        admission_process_id: process.id, admission_phase_id: phase.id, simple_view: "1"
      )
      abrir_na_lista(@application)
    else
      visit edit_admission_application_path(@application, override: true)
      expect(page).to have_selector(edit_div)
    end
  end

  def atualizar(application = @application)
    if na_lista?
      within(find(edit_div(application)).find(:xpath, "./ancestor::form")) do
        find("input[type='submit'][value='Atualizar']", visible: :all).click
      end
    else
      find("input[type='submit'][value='Atualizar']").click
    end
  end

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

  def caixa(application = @application)
    find("#{edit_div(application)} .filled-form-toggle")
  end

  def formacao(institution)
    ".//ol[contains(concat(' ', normalize-space(@class), ' '), ' scholarity ')]" \
      "[.//input[@value=#{institution.to_json}]]"
  end

  def expect_visivel(institution, application = @application)
    within(edit_div(application)) do
      expect(page).to have_xpath(formacao(institution), visible: true)
    end
  end

  def expect_escondida(institution, application = @application)
    within(edit_div(application)) do
      expect(page).to have_xpath(formacao(institution), visible: :all)
      expect(page).to have_no_xpath(formacao(institution), visible: true)
    end
  end

  def remover(institution, application = @application)
    within(edit_div(application)) do
      within(:xpath, formacao(institution)) do
        click_link I18n.t("admissions.apply.edit.scholarity.remove")
      end
    end
    # O cocoon marca o _destroy e esconde a linha num timer, depois do clique.
    expect_escondida(institution, application)
  end

  def existe?(scholarity)
    Admissions::FilledFormFieldScholarity.exists?(scholarity.id)
  end

  def titulo(texto) = find("h5", text: texto)

  # O corpo da area recolhivel vem logo depois do titulo (toggable_area).
  def corpo(texto) = titulo(texto).find(:xpath, "following-sibling::*[1]", visible: :all)

  def caixa_da_inscricao = within(edit_div) { corpo("Candidatura").find(".filled-form-toggle") }
  def caixa_da_fase = within(edit_div) { corpo("Fase 1 (Compartilhado)").find(".filled-form-toggle") }

  { "na lista" => true, "em página inteira" => false }.each do |onde, lista|
    context "#{onde}, com duas formações gravadas" do
      define_method(:na_lista?) { lista }

      before(:each) do
        template = template_de_formacao
        process = create_closed_admission_process(template, simple_url: "toggle-#{SecureRandom.hex(4)}")
        phase = add_phase(process, 1)
        @application = create_application(process, name: "Ana", email: "ana@example.com", admission_phase: phase)
        create_application(process, name: "Bia", email: "bia@example.com", admission_phase: phase)
        @removida, @mantida = gravar_formacoes(@application, "UFF", "UFRJ")
        abrir(process, phase)
        within(edit_div) { check habilitar_rotulo }
      end

      # Controle de E1 a E3: o cenario da recusa monta.
      it "controle: sem remover, a recusa devolve as duas formações na tela, com o formulário ligado" do
        recusar
        expect(caixa).to be_checked
        expect_visivel("UFF")
        expect_visivel("UFRJ")
      end

      it "E1: a formação removida segue escondida depois da recusa; o reenvio sem religar a apaga" do
        remover("UFF")
        recusar
        expect(caixa).to be_checked
        expect_escondida("UFF")
        expect_visivel("UFRJ")
        reenviar
        expect(existe?(@removida)).to be false
        expect(existe?(@mantida)).to be true
      end

      it "E2: depois da recusa, desligado o formulário, a formação removida volta e o reenvio a mantém" do
        remover("UFF")
        recusar
        expect_escondida("UFF")
        within(edit_div) { uncheck habilitar_rotulo }
        expect_visivel("UFF")
        reenviar
        expect(existe?(@removida)).to be true
      end

      it "E3: depois da recusa, desligado e religado de novo, a formação removida volta a ficar escondida" do
        remover("UFF")
        recusar
        within(edit_div) { uncheck habilitar_rotulo }
        expect_visivel("UFF")
        within(edit_div) { check habilitar_rotulo }
        expect_escondida("UFF")
      end

      # Controle de E4: o cenario sem recusa monta.
      it "controle: sem desligar, a formação removida segue escondida e o envio a apaga" do
        remover("UFF")
        atualizar
        expect(page).to have_no_selector(edit_div)
        expect(existe?(@removida)).to be false
        expect(existe?(@mantida)).to be true
      end

      it "E4: desligado depois da remoção, a formação volta a aparecer e o envio a mantém no banco" do
        remover("UFF")
        within(edit_div) { uncheck habilitar_rotulo }
        expect_visivel("UFF")
        atualizar
        expect(page).to have_no_selector(edit_div)
        expect(existe?(@removida)).to be true
      end

      it "E4: desligado e religado, a formação some de novo e o envio a apaga" do
        remover("UFF")
        within(edit_div) { uncheck habilitar_rotulo }
        expect_visivel("UFF")
        within(edit_div) { check habilitar_rotulo }
        expect_escondida("UFF")
        atualizar
        expect(page).to have_no_selector(edit_div)
        expect(existe?(@removida)).to be false
        expect(existe?(@mantida)).to be true
      end

      it "E6: a formação não removida segue visível, ligado ou desligado, antes e depois da recusa" do
        remover("UFF")
        expect_visivel("UFRJ")
        within(edit_div) { uncheck habilitar_rotulo }
        expect_visivel("UFF")
        expect_visivel("UFRJ")
        within(edit_div) { check habilitar_rotulo }
        expect_escondida("UFF")
        expect_visivel("UFRJ")
        recusar
        expect_visivel("UFRJ")
        within(edit_div) { check habilitar_rotulo }
        expect_escondida("UFF")
        expect_visivel("UFRJ")
      end
    end

    # E5: o pedido de carta fica fora de qualquer formulario desligavel, e a
    # remocao dele vai no envio mesmo com o formulario desligado.
    context "#{onde}, com um pedido de carta gravado" do
      define_method(:na_lista?) { lista }

      before(:each) do
        template = create_admission_template("Inscricao", { "Apelido" => Admissions::FormField::STRING })
        letter_template = FactoryBot.create(
          :form_template, name: "Carta", template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
        )
        process = create_closed_admission_process(template, simple_url: "toggle-carta-#{SecureRandom.hex(4)}",
          letter_template:, min_letters: 0, max_letters: 3)
        phase = add_phase(process, 1)
        @application = create_application(process, name: "Ana", email: "ana@example.com", admission_phase: phase)
        create_application(process, name: "Bia", email: "bia@example.com", admission_phase: phase)
        @carta = FactoryBot.create(:letter_request, admission_application: @application, name: "Recomendador",
          email: "recomendador@example.com")
        abrir(process, phase)
      end

      def pedido = "#{edit_div} .letter_request"

      it "controle: sem remover, a recusa devolve o pedido visível" do
        recusar
        expect(page).to have_css(pedido, visible: true)
      end

      it "E5: o pedido removido segue escondido depois da recusa, e o reenvio o apaga" do
        within(edit_div) { find(".remove-letter a").click }
        expect(page).to have_no_css(pedido, visible: true)
        recusar
        expect(page).to have_css(pedido, visible: :all)
        expect(page).to have_no_css(pedido, visible: true)
        reenviar
        expect(Admissions::LetterRequest.exists?(@carta.id)).to be false
      end
    end
  end

  # E7
  context "na lista, com duas edições abertas, cada uma com uma formação" do
    define_method(:na_lista?) { true }

    before(:each) do
      template = template_de_formacao
      process = create_closed_admission_process(template, simple_url: "toggle-duas-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1)
      @a = create_application(process, name: "Ana", admission_phase: phase)
      @b = create_application(process, name: "Bia", admission_phase: phase)
      gravar_formacoes(@a, "UFF")
      gravar_formacoes(@b, "UFRJ")
      visit admission_applications_path(
        admission_process_id: process.id, admission_phase_id: phase.id, simple_view: "1"
      )
      abrir_na_lista(@a)
      abrir_na_lista(@b)
      within(edit_div(@a)) { check habilitar_rotulo }
      remover("UFF", @a)
    end

    it "controle: o Habilitar da segunda liga e desliga o formulário dela" do
      within(edit_div(@b)) { check habilitar_rotulo }
      remover("UFRJ", @b)
      within(edit_div(@b)) { uncheck habilitar_rotulo }
      expect(caixa(@b)).not_to be_checked
    end

    it "E7: o Habilitar de uma edição não mexe na formação removida da outra" do
      within(edit_div(@b)) { check habilitar_rotulo }
      expect_escondida("UFF", @a)
      within(edit_div(@b)) { uncheck habilitar_rotulo }
      expect_escondida("UFF", @a)

      within(edit_div(@a)) { uncheck habilitar_rotulo }
      expect_visivel("UFF", @a)
      within(edit_div(@b)) { check habilitar_rotulo }
      expect_visivel("UFF", @a)
      within(edit_div(@b)) { uncheck habilitar_rotulo }
      expect_visivel("UFF", @a)
    end
  end

  # E8: a inscricao e o formulario compartilhado da fase, cada um com a sua
  # caixa, na mesma edicao.
  context "em página inteira, com a inscrição e o formulário da fase na mesma edição" do
    define_method(:na_lista?) { false }

    before(:each) do
      template = template_de_formacao
      compartilhado = create_admission_template("Avaliacao da fase", { "Parecer" => Admissions::FormField::STRING })
      process = create_closed_admission_process(template, simple_url: "toggle-fase-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1, shared_form: compartilhado)
      @application = create_application(process, name: "Ana", admission_phase: phase)
      gravar_formacoes(@application, "UFF")
      abrir(process, phase)
      within(edit_div) { within(corpo("Candidatura")) { check habilitar_rotulo } }
      remover("UFF")
    end

    it "controle: a caixa da fase liga e desliga o formulário da fase" do
      caixa_da_fase.check
      within(edit_div) { expect(page).to have_field("Parecer", disabled: false) }
      caixa_da_fase.uncheck
      within(edit_div) { expect(page).to have_field("Parecer", disabled: true) }
    end

    it "E8: a caixa da fase não mexe na formação removida da inscrição" do
      caixa_da_fase.check
      expect_escondida("UFF")
      caixa_da_fase.uncheck
      expect_escondida("UFF")

      within(edit_div) { within(corpo("Candidatura")) { uncheck habilitar_rotulo } }
      expect_visivel("UFF")
      caixa_da_fase.check
      expect_visivel("UFF")
      caixa_da_fase.uncheck
      expect_visivel("UFF")
    end
  end

  # E8 no sentido inverso: a formacao gravada no formulario da fase, removida,
  # so responde a caixa da fase.
  context "em página inteira, com uma formação gravada no formulário da fase" do
    define_method(:na_lista?) { false }

    before(:each) do
      template = template_de_formacao
      compartilhado = FactoryBot.create(:form_template, name: "Avaliacao da fase")
      campo_da_fase = campo_de_formacao(compartilhado, "Formacao da fase")
      process = create_closed_admission_process(template, simple_url: "toggle-fase-formacao-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1, shared_form: compartilhado)
      @application = create_application(process, name: "Ana", admission_phase: phase)
      @da_inscricao, = gravar_formacoes(@application, "INSCUNI")
      resultado = FactoryBot.create(:admission_phase_result, admission_phase: phase,
        admission_application: @application,
        filled_form: FactoryBot.create(:filled_form, form_template: compartilhado, is_filled: true))
      @da_fase, = gravar_formacoes_em(resultado.filled_form, campo_da_fase, "FASEUNI")
      abrir(process, phase)
    end

    it "controle: com a caixa da fase ligada, a formação da fase é removida e o envio a apaga" do
      caixa_da_fase.check
      remover("FASEUNI")
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(existe?(@da_fase)).to be false
      expect(existe?(@da_inscricao)).to be true
    end

    it "E8: a caixa da inscrição não mexe na formação removida da fase; a da fase mostra e esconde" do
      caixa_da_fase.check
      remover("FASEUNI")
      caixa_da_inscricao.check
      expect_escondida("FASEUNI")
      caixa_da_inscricao.uncheck
      expect_escondida("FASEUNI")
      expect_visivel("INSCUNI")
      caixa_da_fase.uncheck
      expect_visivel("FASEUNI")
      caixa_da_inscricao.check
      expect_visivel("FASEUNI")
      caixa_da_fase.check
      expect_escondida("FASEUNI")
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(existe?(@da_fase)).to be false
      expect(existe?(@da_inscricao)).to be true
    end
  end
end
