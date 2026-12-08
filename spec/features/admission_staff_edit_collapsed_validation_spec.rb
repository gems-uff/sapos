# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: na edicao da candidatura pela equipe (edicao administrativa, na
# lista ou em pagina inteira), campo reprovado dentro de area recolhida. O
# envio abre as areas em volta do campo, inclusive aninhadas (formulario de
# fase anterior, recolhido, com grupo recolhido dentro), e a mensagem aparece
# nele. Com duas edicoes abertas na lista, abre a area da edicao enviada e
# nada muda na outra.
RSpec.describe "Edição da candidatura pela equipe: validação em área recolhida", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  before(:each) do
    login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
  end

  def edit_div(application)
    "#as_admissions__admission_applications-#{application.id}-edit-div"
  end

  def open_override_edit(application)
    within(find("tr", text: application.name)) do
      find(".advanced-config").click
      find(".edit-override").click
    end
    expect(page).to have_selector(edit_div(application))
  end

  def atualizar(application)
    within(find(edit_div(application)).find(:xpath, "./ancestor::form")) do
      find("input[type='submit'][value='Atualizar']", visible: :all).click
    end
    wait_for_ajax
  end

  def titulo(texto)
    find("h5", text: texto)
  end

  # O corpo da area recolhivel vem logo depois do titulo (toggable_area).
  def corpo(texto)
    titulo(texto).find(:xpath, "following-sibling::*[1]", visible: :all)
  end

  # A6: o formulario compartilhado da fase 1 aparece recolhido quando a
  # candidatura ja esta na fase 2, e a edicao administrativa pode altera-lo.
  context "com o formulário de uma fase anterior recolhido e um grupo recolhido dentro dele" do
    before(:each) do
      template = create_admission_template("Inscricao", { "Apelido" => Admissions::FormField::STRING })
      compartilhado = create_admission_template("Avaliacao da fase", {
        "Avaliacao" => Admissions::FormField::GROUP,
        "Parecer" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } },
      })
      process = create_closed_admission_process(template, simple_url: "aninhada-#{SecureRandom.hex(4)}")
      add_phase(process, 1, shared_form: compartilhado)
      fase2 = add_phase(process, 2)
      @application = create_application(process, name: "Ana", admission_phase: fase2)
      visit admission_applications_path(
        admission_process_id: process.id, admission_phase_id: fase2.id, simple_view: "1"
      )
      open_override_edit(@application)
      within(edit_div(@application)) do
        expect(page).to have_no_field("Parecer", visible: true)
        within(titulo("Fase 1 (Compartilhado)")) { click_link "Mostrar" }
        within(corpo("Fase 1 (Compartilhado)")) { check "Habilitar formulário nesta submissão" }
      end
    end

    it "controle: com as áreas abertas, o envio para no Parecer em branco" do
      atualizar(@application)
      within(edit_div(@application)) { expect_foco_no_campo("Parecer") }
    end

    it "com as duas áreas recolhidas, o envio abre as duas, e o link volta a recolher" do
      within(edit_div(@application)) do
        within(titulo("Avaliacao")) { click_link "Ocultar" }
        within(titulo("Fase 1 (Compartilhado)")) { click_link "Ocultar" }
        expect(page).to have_no_field("Parecer", visible: true)
      end

      atualizar(@application)

      within(edit_div(@application)) do
        expect(page).to have_field("Parecer", visible: true)
        expect_foco_no_campo("Parecer")
        within(titulo("Fase 1 (Compartilhado)")) { expect(page).to have_link("Ocultar") }
        within(titulo("Avaliacao")) { expect(page).to have_link("Ocultar") }

        within(titulo("Fase 1 (Compartilhado)")) { click_link "Ocultar" }
        expect(page).to have_no_field("Parecer", visible: true)
        within(titulo("Fase 1 (Compartilhado)")) { expect(page).to have_link("Mostrar") }
      end
    end
  end

  # A9
  context "com duas edições abertas na lista" do
    before(:each) do
      template = create_admission_template("Inscricao", {
        "Dados complementares" => Admissions::FormField::GROUP,
        "Apelido" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } },
      })
      process = create_closed_admission_process(template, simple_url: "duas-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1)
      @a = create_application(process, name: "Ana", admission_phase: phase)
      @b = create_application(process, name: "Bia", admission_phase: phase)
      visit admission_applications_path(
        admission_process_id: process.id, admission_phase_id: phase.id, simple_view: "1"
      )
      open_override_edit(@a)
      open_override_edit(@b)
      # A edicao enviada e a segunda tambem na ordem da pagina.
      expect(page.evaluate_script(<<~JS)).to be true
        !!(document.querySelector(#{edit_div(@a).to_json})
          .compareDocumentPosition(document.querySelector(#{edit_div(@b).to_json}))
          & Node.DOCUMENT_POSITION_FOLLOWING)
      JS
      within(edit_div(@b)) { check "Habilitar formulário nesta submissão" }
      within(edit_div(@a)) { within(titulo("Dados complementares")) { click_link "Ocultar" } }
    end

    it "controle: com o grupo da segunda aberto, o envio dela para no Apelido em branco" do
      atualizar(@b)
      within(edit_div(@b)) { expect_foco_no_campo("Apelido") }
      within(edit_div(@a)) { expect(page).to have_no_field("Apelido", visible: true, disabled: :all) }
    end

    it "com o grupo da segunda recolhido, o envio abre o grupo da segunda e não mexe na primeira" do
      within(edit_div(@b)) do
        within(titulo("Dados complementares")) { click_link "Ocultar" }
        expect(page).to have_no_field("Apelido", visible: true)
      end

      atualizar(@b)

      within(edit_div(@b)) do
        expect(page).to have_field("Apelido", visible: true)
        expect_foco_no_campo("Apelido")
        within(titulo("Dados complementares")) { expect(page).to have_link("Ocultar") }
      end
      within(edit_div(@a)) do
        expect(page).to have_field("Apelido", visible: :all, disabled: true)
        expect(page).to have_no_field("Apelido", visible: true, disabled: :all)
        within(titulo("Dados complementares")) { expect(page).to have_link("Mostrar") }
      end
    end
  end

  # A9 com a primeira edicao tambem habilitada, com o grupo recolhido e o
  # Apelido em branco: o envio da segunda nao mexe nela.
  context "com duas edições habilitadas na lista, as duas com o grupo recolhido" do
    before(:each) do
      template = create_admission_template("Inscricao", {
        "Dados complementares" => Admissions::FormField::GROUP,
        "Apelido" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } },
      })
      process = create_closed_admission_process(template, simple_url: "duas-habilitadas-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1)
      @a = create_application(process, name: "Ana", admission_phase: phase)
      @b = create_application(process, name: "Bia", admission_phase: phase)
      visit admission_applications_path(
        admission_process_id: process.id, admission_phase_id: phase.id, simple_view: "1"
      )
      open_override_edit(@a)
      open_override_edit(@b)
      [@a, @b].each do |application|
        within(edit_div(application)) do
          check "Habilitar formulário nesta submissão"
          within(titulo("Dados complementares")) { click_link "Ocultar" }
        end
      end
    end

    it "controle: o envio da primeira abre o grupo da primeira" do
      atualizar(@a)
      within(edit_div(@a)) { expect_foco_no_campo("Apelido") }
      within(edit_div(@b)) { expect(page).to have_no_field("Apelido", visible: true) }
    end

    it "o envio da segunda abre só o grupo da segunda" do
      atualizar(@b)
      within(edit_div(@b)) { expect_foco_no_campo("Apelido") }
      within(edit_div(@a)) do
        expect(page).to have_no_field("Apelido", visible: true)
        within(titulo("Dados complementares")) { expect(page).to have_link("Mostrar") }
      end
    end
  end

  # A2 na area "Carta de X" da edicao aberta como pagina inteira: o formulario
  # da carta ainda nao respondida, que a edicao administrativa preenche.
  context "em página inteira, com a carta de recomendação recolhida e um campo obrigatório nela" do
    before(:each) do
      template = create_admission_template("Inscricao", { "Apelido" => Admissions::FormField::STRING })
      letter_template = create_admission_template(
        "Carta", { "Parecer" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } } },
        template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
      )
      process = create_closed_admission_process(template, simple_url: "carta-inteira-#{SecureRandom.hex(4)}",
        letter_template:, min_letters: 0, max_letters: 3)
      phase = add_phase(process, 1)
      @application = create_application(process, name: "Ana", admission_phase: phase)
      FactoryBot.create(:letter_request, admission_application: @application, name: "Recomendador",
        email: "recomendador@example.com",
        filled_form: FactoryBot.create(:filled_form, form_template: letter_template, is_filled: false))
      visit edit_admission_application_path(@application, override: true)
      expect(page).to have_selector(edit_div(@application))
      within(corpo("Carta de Recomendador")) { check "Habilitar formulário nesta submissão" }
    end

    def atualizar_pagina
      find("input[type='submit'][value='Atualizar']").click
    end

    it "controle: com a carta aberta, o envio para no Parecer" do
      atualizar_pagina
      expect_foco_no_campo("Parecer")
    end

    it "com a carta recolhida, o envio abre a carta e para no Parecer" do
      within(titulo("Carta de Recomendador")) { click_link "Ocultar" }
      expect(page).to have_no_field("Parecer", visible: true)
      atualizar_pagina
      expect(page).to have_field("Parecer", visible: true)
      expect_foco_no_campo("Parecer")
      within(titulo("Carta de Recomendador")) { expect(page).to have_link("Ocultar") }
    end
  end
end
