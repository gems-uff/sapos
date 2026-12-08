# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: o aviso de saida da pagina (window.onbeforeunload, armado pelo
# application.js) so pode ser desligado quando o envio do formulario de
# template acontece e vai descarregar a pagina. Envio barrado, pela validacao
# propria ou pela do navegador, ou cancelado por outro handler, deixa o aviso
# armado: quem fecha a aba depois perde o que preencheu. Na edicao pela equipe
# aberta na lista, o envio vai pelo iframe ou por AJAX do active_scaffold, nao
# descarrega a pagina, e o aviso continua valendo para o resto dela.
#
# O envio barrado pela validacao propria na inscricao esta em
# admission_apply_reveal_edge_cases_spec.rb.
RSpec.describe "Formulário de template: aviso de saída da página", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  def processo_com(template, **attrs)
    FactoryBot.create(
      :admission_process, {
        name: "Mestrado", simple_url: "aviso-#{SecureRandom.hex(4)}",
        form_template: template, start_date: Date.current - 10.days,
        end_date: Date.current + 10.days, edit_date: Date.current + 20.days
      }.merge(attrs)
    )
  end

  def recolher(grupo)
    within(find("h5", text: grupo)) { click_link "Ocultar" }
  end

  context "na inscrição" do
    before(:each) do
      template = create_admission_template("Inscricao", {
        "Outros dados" => Admissions::FormField::GROUP,
        "Apelido" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } },
      })
      visit new_admission_apply_path(admission_id: processo_com(template).simple_id)
      expect(aviso_de_saida_armado?).to be true
    end

    # C2
    it "o navegador barra no nome em branco, visível, e o aviso continua armado" do
      find("#submit").click
      expect_foco_em("#record_name")
      expect(page).to have_current_path(/apply\/new/)
      expect(aviso_de_saida_armado?).to be true
    end

    # C2
    it "o navegador barra no Apelido em branco, no grupo recolhido, e o aviso continua armado" do
      find("#record_name").set("Ana")
      find("#record_email").set("ana@example.com")
      recolher("Outros dados")
      find("#submit").click
      expect_foco_no_campo("Apelido")
      expect(page).to have_current_path(/apply\/new/)
      expect(aviso_de_saida_armado?).to be true
    end

    # C3
    it "controle: no envio que segue, o aviso está desligado quando a página sai" do
      find("#record_name").set("Ana")
      find("#record_email").set("ana@example.com")
      fill_in "Apelido", with: "Aninha"
      registrar_aviso_na_saida
      find("#submit").click
      expect(page).to have_current_path(admissions_path)
      expect(aviso_na_saida).to eq "desligado"
    end

    # C3 pelo Enter, que envia pelo mesmo caminho do botao.
    it "controle: no envio pelo Enter que segue, o aviso está desligado quando a página sai" do
      find("#record_name").set("Ana")
      find("#record_email").set("ana@example.com")
      fill_in "Apelido", with: "Aninha"
      registrar_aviso_na_saida
      find("#record_name").send_keys(:enter)
      expect(page).to have_current_path(admissions_path)
      expect(aviso_na_saida).to eq "desligado"
    end

    # Outro handler do formulario cancela o envio depois de as validacoes
    # passarem: a pagina nao sai, e o aviso fica.
    it "o envio cancelado por outro handler deixa o aviso armado" do
      find("#record_name").set("Ana")
      find("#record_email").set("ana@example.com")
      fill_in "Apelido", with: "Aninha"
      page.execute_script(<<~JS)
        window.issue605Cancelados = 0;
        document.getElementById("apply_form").addEventListener("submit", function (e) {
          e.preventDefault();
          window.issue605Cancelados += 1;
        });
      JS
      find("#submit").click
      expect(page).to have_current_path(/apply\/new/)
      expect(page.evaluate_script("window.issue605Cancelados")).to eq 1
      expect(aviso_de_saida_armado?).to be true
    end
  end

  context "na carta de recomendação" do
    before(:each) do
      letter_template = create_admission_template(
        "Carta", {
          "Comentario" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } }
        },
        template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
      )
      process = FactoryBot.create(
        :admission_process, simple_url: "aviso-carta-#{SecureRandom.hex(4)}", letter_template:,
        start_date: Date.current - 10.days, end_date: Date.current + 10.days
      )
      application = FactoryBot.create(:admission_application, admission_process: process, name: "Candidata")
      carta = FactoryBot.create(
        :letter_request, admission_application: application, name: "Recomendador",
        email: "recomendador@example.com",
        filled_form: FactoryBot.create(:filled_form, form_template: letter_template, is_filled: false)
      )
      visit admission_letter_path(admission_id: process.simple_id, id: carta.access_token)
    end

    # C3
    it "controle: no envio que segue, o aviso está desligado quando a página sai" do
      fill_in "Comentario", with: "Recomendo"
      registrar_aviso_na_saida
      find("#submit").click
      expect(page).to have_content(I18n.t("admissions.letters.update.success"))
      expect(aviso_na_saida).to eq "desligado"
    end

    # C2
    it "o navegador barra no Comentario em branco, e o aviso continua armado" do
      find("#submit").click
      expect_foco_no_campo("Comentario")
      expect(aviso_de_saida_armado?).to be true
    end
  end

  context "na pré-visualização do template" do
    before(:each) do
      login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
      template = create_admission_template("Inscricao", { "Comentario" => Admissions::FormField::STRING })
      visit preview_form_template_path(template)
    end

    # C3
    it "controle: no envio que segue, o aviso está desligado quando a página sai" do
      fill_in "Comentario", with: "Texto"
      registrar_aviso_na_saida
      find("#submit").click
      expect(page).to have_content(I18n.t("active_scaffold.admissions/form_template.preview.valid"))
      expect(aviso_na_saida).to eq "desligado"
    end
  end

  # C4: na edicao pela equipe aberta na lista o envio nao descarrega a pagina;
  # o aviso continua armado depois do "Atualizar", barrado ou nao.
  context "na edição da candidatura pela equipe" do
    before(:each) do
      login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
    end

    def abrir_edicao_com(fields)
      template = create_admission_template("Inscricao", fields)
      process = create_closed_admission_process(template, simple_url: "aviso-equipe-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1)
      @application = create_application(process, name: "Ana", admission_phase: phase)
      visit admission_applications_path(
        admission_process_id: process.id, admission_phase_id: phase.id, simple_view: "1"
      )
      within(find("tr", text: @application.name)) do
        find(".advanced-config").click
        find(".edit-override").click
      end
      expect(page).to have_selector(edit_div)
      # Na lista, o form vai pelo iframe (target) ou por AJAX (data-remote).
      expect(page.evaluate_script(<<~JS)).to be true
        (function () {
          var form = document.querySelector(#{edit_div.to_json}).closest("form");
          return form.hasAttribute("target") || form.hasAttribute("data-remote");
        })()
      JS
      expect(aviso_de_saida_armado?).to be true
    end

    def edit_div
      "#as_admissions__admission_applications-#{@application.id}-edit-div"
    end

    def atualizar
      within(find(edit_div).find(:xpath, "./ancestor::form")) do
        find("input[type='submit'][value='Atualizar']", visible: :all).click
      end
      wait_for_ajax
    end

    it "controle: barrado pela validação própria, o aviso continua armado" do
      abrir_edicao_com("Bolsa" => {
        field_type: Admissions::FormField::RADIO,
        configuration: { "required" => true, "values" => ["Sim", "Nao"] }
      })
      within(edit_div) { check "Habilitar formulário nesta submissão" }
      atualizar
      within(edit_div) { expect_foco_em("input[type=radio]") }
      expect(aviso_de_saida_armado?).to be true
    end

    it "barrado pelo navegador, o aviso continua armado" do
      abrir_edicao_com("Apelido" => {
        field_type: Admissions::FormField::STRING, configuration: { "required" => true }
      })
      within(edit_div) { check "Habilitar formulário nesta submissão" }
      atualizar
      within(edit_div) { expect_foco_no_campo("Apelido") }
      expect(page).to have_selector(edit_div)
      expect(aviso_de_saida_armado?).to be true
    end

    it "atualizado, o aviso continua armado" do
      abrir_edicao_com("Apelido" => Admissions::FormField::STRING)
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(aviso_de_saida_armado?).to be true
    end
  end

  # A edicao pela equipe tambem abre como pagina inteira (o endereco do link de
  # edicao, numa aba, sem XHR). Ai o active_scaffold monta o form sem o iframe
  # de envio e sem data-remote, e o "Atualizar" descarrega a pagina: o aviso
  # tem de estar desligado quando ela sai, ou o navegador pede confirmacao.
  context "na edição da candidatura pela equipe aberta como página inteira" do
    before(:each) do
      login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
    end

    def abrir_pagina_de_edicao_com(fields)
      template = create_admission_template("Inscricao", fields)
      process = create_closed_admission_process(template, simple_url: "aviso-inteira-#{SecureRandom.hex(4)}")
      phase = add_phase(process, 1)
      @application = create_application(process, name: "Ana", admission_phase: phase)
      visit edit_admission_application_path(@application, override: true)
      expect(page).to have_selector(edit_div)
      # Sem target nem data-remote, o envio descarrega a pagina.
      expect(page.evaluate_script(<<~JS)).to eq [nil, nil]
        (function () {
          var form = document.querySelector("form.as_form.update");
          return [form.getAttribute("target"), form.getAttribute("data-remote")];
        })()
      JS
      expect(aviso_de_saida_armado?).to be true
    end

    def edit_div
      "#as_admissions__admission_applications-#{@application.id}-edit-div"
    end

    def atualizar
      find("input[type='submit'][value='Atualizar']").click
    end

    it "no envio que segue, o aviso está desligado quando a página sai, e a candidatura é gravada" do
      abrir_pagina_de_edicao_com("Apelido" => Admissions::FormField::STRING)
      fill_in "record_name", with: "Ana Maria"
      registrar_aviso_na_saida
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(aviso_na_saida).to eq "desligado"
      expect(@application.reload.name).to eq "Ana Maria"
    end

    it "barrado pelo navegador, o aviso continua armado" do
      abrir_pagina_de_edicao_com("Apelido" => {
        field_type: Admissions::FormField::STRING, configuration: { "required" => true }
      })
      within(edit_div) { check "Habilitar formulário nesta submissão" }
      atualizar
      within(edit_div) { expect_foco_no_campo("Apelido") }
      expect(aviso_de_saida_armado?).to be true
    end
  end
end
