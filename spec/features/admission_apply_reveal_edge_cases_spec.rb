# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: o envio barrado abre a area recolhida do campo que reprovou
# (admission_apply_collapsed_validation_spec.rb). Aqui, o que ele nao pode
# fazer: abrir outra coisa que esteja escondida, ou abrir a area de um campo
# que reprovou num envio anterior; e o aviso de saida da pagina tem de voltar
# depois do envio barrado. A linha removida que segue escondida no envio
# barrado esta em admission_apply_removed_row_spec.rb.
RSpec.describe "Admission apply: o que o envio barrado não abre", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  def processo_com(template)
    process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "barrado-#{SecureRandom.hex(4)}",
      form_template: template, start_date: Date.current - 10.days,
      end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    yield process if block_given?
    process
  end

  def recolher(grupo)
    within(find("h5", text: grupo)) { click_link "Ocultar" }
  end

  context "com uma data e uma bolsa em grupos diferentes" do
    before(:each) do
      template = create_admission_template("Inscricao", {
        "Grupo da data" => Admissions::FormField::GROUP,
        "Inicio" => Admissions::FormField::DATE,
        "Grupo da bolsa" => Admissions::FormField::GROUP,
        "Bolsa" => {
          field_type: Admissions::FormField::RADIO,
          configuration: { "required" => true, "values" => ["Sim", "Nao"] }
        },
      })
      visit new_admission_apply_path(admission_id: processo_com(template).simple_id)
    end

    it "controle: com a bolsa em branco, o envio para nela" do
      find("#submit").click
      expect(page).to have_field("Sim", type: "radio", visible: true)
    end

    # A mensagem que a validacao da bolsa deixou no primeiro envio continua no
    # campo depois de respondida, porque o envio seguinte para antes dela.
    it "a bolsa respondida não reabre o grupo dela quando a data reprova" do
      find("#submit").click
      choose "Sim"
      recolher("Grupo da bolsa")
      fill_in "Inicio", with: "99/99/9999"
      find("#submit").click
      expect_foco_no_campo("Inicio")
      expect(page).to have_no_field("Sim", type: "radio", visible: true)
    end

    it "o aviso de saída da página volta depois do envio barrado" do
      expect(page.evaluate_script("window.onbeforeunload !== null")).to be true
      find("#submit").click
      expect(page.evaluate_script("window.onbeforeunload !== null")).to be true
    end
  end

  # As validacoes de data de uma formacao acrescentada na tela entram no fim de
  # window.customFormValidations (cocoon:after-insert), depois das que a
  # pagina registrou ao carregar, fora da ordem da pagina. A mensagem que a
  # data da formacao recebeu no primeiro envio continua no campo depois de
  # corrigida, porque no envio seguinte a data do grupo reprova antes de a dela
  # rodar de novo.
  context "com uma formação acrescentada na tela e uma data num grupo adiante" do
    # O calendario que abre ao digitar a data cobre o titulo do grupo, no
    # Chrome; o Escape o fecha.
    def digitar_data(campo, valor)
      campo.set(valor)
      campo.send_keys(:escape)
    end

    before(:each) do
      template = create_admission_template("Inscricao", {
        "Formacao" => {
          field_type: Admissions::FormField::SCHOLARITY,
          configuration: { "values" => ["Graduação"], "statuses" => ["Completo"] }
        },
        "Grupo da data" => Admissions::FormField::GROUP,
        "Inicio" => Admissions::FormField::DATE,
      })
      visit new_admission_apply_path(admission_id: processo_com(template).simple_id)
      find("#record_name").set("Ana")
      find("#record_email").set("ana@example.com")
    end

    it "controle: sem a formação, a data inválida no grupo recolhido abre o grupo" do
      digitar_data(find_field("Inicio"), "99/99/9999")
      recolher("Grupo da data")
      find("#submit").click
      expect(page).to have_field("Inicio", visible: true)
      expect_foco_no_campo("Inicio")
    end

    it "corrigida a data da formação, a data do grupo recolhido abre o grupo dela" do
      click_link I18n.t("admissions.apply.edit.scholarity.add")
      digitar_data(find("input.scholarity-start_date"), "99/99/9999")
      find("#submit").click
      expect_foco_em("input.scholarity-start_date")
      expect(page).to have_current_path(/apply\/new/)

      digitar_data(find("input.scholarity-start_date"), "01/02/2020")
      digitar_data(find_field("Inicio"), "99/99/9999")
      recolher("Grupo da data")
      find("#submit").click
      expect(page).to have_field("Inicio", visible: true)
      expect_foco_no_campo("Inicio")
    end

    # A7 com a mensagem antiga antes, na ordem da pagina, do campo que
    # reprova: a data da formacao, corrigida, guarda a mensagem do primeiro
    # envio; recolhida, a area dela nao pode reabrir quando a data do grupo
    # adiante reprova.
    context "com a data da formação corrigida depois do primeiro envio" do
      before(:each) do
        click_link I18n.t("admissions.apply.edit.scholarity.add")
        digitar_data(find("input.scholarity-start_date"), "99/99/9999")
        find("#submit").click
        expect_foco_em("input.scholarity-start_date")
        digitar_data(find("input.scholarity-start_date"), "01/02/2020")
        digitar_data(find_field("Inicio"), "99/99/9999")
      end

      it "controle: com a formação aberta, o envio abre o grupo da data" do
        recolher("Grupo da data")
        find("#submit").click
        expect(page).to have_field("Inicio", visible: true)
        expect_foco_no_campo("Inicio")
      end

      it "com a formação recolhida, o envio abre só o grupo da data" do
        recolher("Formacao")
        recolher("Grupo da data")
        find("#submit").click
        expect(page).to have_field("Inicio", visible: true)
        expect_foco_no_campo("Inicio")
        expect(page).to have_no_css("input.scholarity-start_date", visible: true)
      end
    end
  end
end
