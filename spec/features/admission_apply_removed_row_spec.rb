# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: linha gravada que o candidato remove na tela (formacao ou pedido
# de carta, pelo cocoon) fica escondida com _destroy=1, mas os campos dela
# continuam no formulario. Campo obrigatorio em branco, data invalida ou
# e-mail malformado numa linha removida barraria o envio sem mensagem nenhuma,
# porque o campo esta escondido. A linha removida nao participa da validacao:
# o envio segue, e a remocao chega ao servidor (o registro some do banco, o
# que prova que o id e o _destroy da linha foram no envio).
#
# Que a linha removida continua escondida depois do envio barrado esta em
# admission_apply_reveal_edge_cases_spec.rb.
RSpec.describe "Admission apply: linha removida no envio", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  def processo_com(template, **attrs)
    FactoryBot.create(
      :admission_process, {
        name: "Mestrado", simple_url: "removida-#{SecureRandom.hex(4)}",
        form_template: template, start_date: Date.current - 10.days,
        end_date: Date.current + 10.days, edit_date: Date.current + 20.days
      }.merge(attrs)
    )
  end

  # Template so com a formacao, a instituicao obrigatoria.
  def template_de_formacao
    template = FactoryBot.create(:form_template, name: "Inscricao")
    @campo = FactoryBot.create(
      :form_field, form_template: template, name: "Formacao", order: 1,
      field_type: Admissions::FormField::SCHOLARITY,
      configuration: {
        values: ["Graduação"], statuses: ["Completo"], scholarity_institution_required: true
      }.to_json
    )
    template
  end

  # Candidatura ja enviada, com uma formacao gravada.
  def candidatura_com_formacao(process, institution:)
    filled_form = FactoryBot.create(:filled_form, form_template: process.form_template, is_filled: true)
    preenchido = FactoryBot.create(:filled_form_field, filled_form: filled_form, form_field: @campo, value: nil)
    @formacao = FactoryBot.create(:filled_form_field_scholarity, filled_form_field: preenchido,
      level: "Graduação", institution: institution, location: "Niteroi, RJ")
    FactoryBot.create(:admission_application, admission_process: process, filled_form: filled_form)
  end

  def editar(application)
    visit edit_admission_apply_path(
      admission_id: application.admission_process.simple_id, id: application.token
    )
  end

  def expect_envio_aceito
    expect(page).to have_content(I18n.t("admissions.apply.update.edit_notice"))
  end

  def expect_envio_barrado
    expect(page).to have_current_path(/\/edit\z/)
    expect(page).to have_no_content(I18n.t("admissions.apply.update.edit_notice"))
  end

  context "com uma formação gravada com a instituição obrigatória em branco" do
    before(:each) do
      process = processo_com(template_de_formacao)
      # Gravada antes de a instituicao passar a ser obrigatoria.
      editar(candidatura_com_formacao(process, institution: ""))
    end

    # B6
    it "controle: a formação não removida barra o envio na instituição em branco" do
      find("#submit").click
      expect_foco_em("input.scholarity-institution")
      expect_envio_barrado
      expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be true
    end

    # B1
    it "a formação removida não barra o envio, e o registro some do banco" do
      click_link I18n.t("admissions.apply.edit.scholarity.remove")
      expect(page).to have_no_css(".scholarity", visible: true)
      find("#submit").click
      expect_envio_aceito
      expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be false
    end
  end

  # B4: o envio e barrado no navegador por outro campo, o Apelido obrigatorio
  # num grupo recolhido depois da formacao.
  context "com uma formação removida e o envio barrado por outro campo" do
    before(:each) do
      template = template_de_formacao
      FactoryBot.create(:form_field, form_template: template, name: "Outros dados", order: 2,
        field_type: Admissions::FormField::GROUP)
      FactoryBot.create(:form_field, form_template: template, name: "Apelido", order: 3,
        field_type: Admissions::FormField::STRING, configuration: { required: true }.to_json)
      process = processo_com(template)
      # Gravada antes de a instituicao passar a ser obrigatoria.
      editar(candidatura_com_formacao(process, institution: ""))
    end

    def recolher(grupo)
      within(find("h5", text: grupo)) { click_link "Ocultar" }
    end

    it "controle: sem remover, o envio para na instituição em branco" do
      recolher("Outros dados")
      find("#submit").click
      expect_foco_em("input.scholarity-institution")
      expect_envio_barrado
      expect(page).to have_css(".scholarity", visible: true)
    end

    it "a formação removida segue escondida no envio barrado pelo Apelido" do
      click_link I18n.t("admissions.apply.edit.scholarity.remove")
      # O cocoon marca o _destroy e esconde a linha num timer, depois do clique.
      expect(page).to have_no_css(".scholarity", visible: true)
      recolher("Outros dados")
      find("#submit").click
      expect_foco_no_campo("Apelido")
      expect_envio_barrado
      expect(page).to have_no_css(".scholarity", visible: true)
      expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be true
    end
  end

  context "com uma formação gravada e uma data inválida digitada nela" do
    before(:each) do
      process = processo_com(template_de_formacao)
      editar(candidatura_com_formacao(process, institution: "UFF"))
      find("input.scholarity-start_date").set("99/99/9999")
    end

    it "controle: a formação não removida barra o envio na data" do
      find("#submit").click
      expect_foco_em("input.scholarity-start_date")
      expect_envio_barrado
    end

    # B2
    it "a formação removida não barra o envio" do
      click_link I18n.t("admissions.apply.edit.scholarity.remove")
      expect(page).to have_no_css(".scholarity", visible: true)
      find("#submit").click
      expect_envio_aceito
      expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be false
    end
  end

  # O link de remover carta some quando o processo exige um minimo e a tela
  # tem so o minimo (_form_with_letters): sem minimo, ele aparece.
  context "com um pedido de carta gravado e um e-mail malformado digitado nele" do
    before(:each) do
      template = create_admission_template("Inscricao", { "Apelido" => Admissions::FormField::STRING })
      letter_template = FactoryBot.create(
        :form_template, name: "Carta", template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
      )
      process = processo_com(template, letter_template:, min_letters: 0, max_letters: 3)
      application = create_application(process, name: "Ana")
      @carta = FactoryBot.create(
        :letter_request, admission_application: application, name: "Recomendador",
        email: "recomendador@example.com"
      )
      editar(application)
      find(".letter_request input[type=email]").set("nao-e-email")
    end

    it "controle: o pedido não removido barra o envio no e-mail" do
      find("#submit").click
      expect_foco_em(".letter_request input[type=email]")
      expect_envio_barrado
    end

    # B3
    it "o pedido removido não barra o envio, e o registro some do banco" do
      click_link I18n.t("admissions.apply.edit.letter.remove")
      expect(page).to have_no_css(".letter_request", visible: true)
      find("#submit").click
      expect_envio_aceito
      expect(Admissions::LetterRequest.exists?(@carta.id)).to be false
    end
  end

  # Issue #809: o servidor cobra a quantidade sem contar a carta removida, e os
  # links de remover e de adicionar seguem a mesma conta. Contando a linha
  # escondida, a tela deixaria remover a ultima carta exigida e, depois da
  # recusa, nao deixaria adicionar outra.
  context "com duas cartas gravadas, num processo que pede de uma a duas" do
    before(:each) do
      template = create_admission_template("Inscricao", { "Apelido" => Admissions::FormField::STRING })
      letter_template = FactoryBot.create(
        :form_template, name: "Carta", template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
      )
      process = processo_com(template, letter_template:, min_letters: 1, max_letters: 2)
      application = create_application(process, name: "Ana")
      %w[Primeira Segunda].each do |nome|
        FactoryBot.create(:letter_request, admission_application: application, name: nome,
          email: "#{nome.downcase}@example.com")
      end
      @cartas = application.letter_requests
      editar(application)
    end

    it "controle: com as duas, oferece remover e não oferece adicionar" do
      expect(page).to have_css(".remove-letter a", visible: true, count: 2)
      expect(page).to have_no_css("a.add-letter", visible: true)
    end

    it "removida uma, não oferece remover a outra, e a trocada por uma nova é gravada" do
      first(".letter_request").find(".remove-letter a").click

      expect(page).to have_css(".letter_request", visible: true, count: 1)
      expect(page).to have_no_css(".remove-letter a", visible: true)
      find("a.add-letter").click
      within(all(".letter_request", visible: true, count: 2).last) do
        find("input[type=email]").set("nova@example.com")
        find("input[name$='[name]']").set("Nova")
      end
      expect(page).to have_no_css("a.add-letter", visible: true)
      find("#submit").click

      expect_envio_aceito
      expect(@cartas.reload.map(&:name)).to contain_exactly("Segunda", "Nova")
    end

    # A linha em branco nao vai no envio, e a removida nao conta. A pagina que
    # a recusa devolve nao tem linha de carta a vista, mas oferece adicionar.
    it "removida a única e deixada em branco a nova, a recusa ainda deixa adicionar outra" do
      @cartas.find_by!(name: "Segunda").destroy
      page.refresh
      find("a.add-letter").click
      expect(page).to have_css(".letter_request", visible: true, count: 2)
      first(".letter_request").find(".remove-letter a").click
      expect(page).to have_css(".letter_request", visible: true, count: 1)
      find("#submit").click

      expect(page).to have_css("#errorExplanation", text: "É necessário indicar ao menos uma pessoa")
      expect(page).to have_no_css(".letter_request", visible: true)
      find("a.add-letter").click
      within(find(".letter_request", visible: true)) do
        find("input[type=email]").set("nova@example.com")
        find("input[name$='[name]']").set("Nova")
      end
      find("#submit").click

      expect_envio_aceito
      expect(@cartas.reload.map(&:name)).to eq(["Nova"])
    end
  end

  # O servidor recusa o envio por outro motivo (o processo exige uma carta, e
  # o pedido em branco que a tela oferece nao tem campo required: so o
  # servidor o confere). A linha removida volta na pagina marcada como
  # removida (.destroyed), e o form_widgets/cocoon_removed_rows.js a esconde
  # ao carregar.
  context "com uma formação removida e o envio recusado no servidor por outro campo" do
    before(:each) do
      letter_template = FactoryBot.create(
        :form_template, name: "Carta", template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
      )
      process = processo_com(template_de_formacao, letter_template:, min_letters: 0, max_letters: 3)
      application = candidatura_com_formacao(process, institution: "")
      # Gravada sem carta antes de o processo passar a exigir uma.
      process.update_columns(min_letters: 1)
      editar(application)
    end

    def preencher_cartas
      all(".letter_request", visible: true).each_with_index do |carta, i|
        carta.find("input[type=email]").set("recomendador#{i}@example.com")
        carta.find("input[name$='[name]']").set("Recomendador #{i}")
      end
    end

    it "controle: com a formação mantida e preenchida, a carta em branco volta do servidor e o reenvio segue" do
      find("input.scholarity-institution").set("UFF")
      find("#submit").click
      expect(page).to have_css("#errorExplanation")
      preencher_cartas
      find("#submit").click
      expect_envio_aceito
      expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be true
    end

    # B5
    it "a formação removida segue escondida depois da recusa, e o reenvio segue" do
      click_link I18n.t("admissions.apply.edit.scholarity.remove")
      # O cocoon marca o _destroy e esconde a linha num timer, depois do clique.
      expect(page).to have_no_css(".scholarity", visible: true)
      find("#submit").click
      expect(page).to have_css("#errorExplanation")
      expect(page).to have_css(".scholarity", visible: :all)
      expect(page).to have_no_css(".scholarity", visible: true)
      preencher_cartas
      find("#submit").click
      expect_envio_aceito
      expect(Admissions::FilledFormFieldScholarity.exists?(@formacao.id)).to be false
    end
  end

  # B5 com pedido de carta. O servidor recusa pelo nome em branco de outro
  # pedido, que a tela nao confere (sem required).
  context "com um pedido de carta removido e o envio recusado no servidor pelo nome de outro pedido" do
    before(:each) do
      template = create_admission_template("Inscricao", { "Apelido" => Admissions::FormField::STRING })
      letter_template = FactoryBot.create(
        :form_template, name: "Carta", template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
      )
      process = processo_com(template, letter_template:, min_letters: 0, max_letters: 3)
      application = create_application(process, name: "Ana")
      @removida = FactoryBot.create(:letter_request, admission_application: application, name: "Removida",
        email: "removida@example.com")
      @outra = FactoryBot.create(:letter_request, admission_application: application, name: "Outra",
        email: "outra@example.com")
      editar(application)
      find_field("record[letter_requests_attributes][1][name]").set("")
    end

    it "controle: sem remover, a recusa volta com os dois pedidos visíveis" do
      find("#submit").click
      expect(page).to have_css("#errorExplanation")
      expect(page).to have_css(".letter_request", visible: true, count: 2)
    end

    it "o pedido removido segue escondido depois da recusa, e o reenvio o apaga" do
      first(".letter_request input[type=email]").set("nao-e-email")
      first(".letter_request").find(".remove-letter a").click
      # O cocoon marca o _destroy e esconde a linha num timer, depois do clique.
      expect(page).to have_css(".letter_request", visible: true, count: 1)
      find("#submit").click
      expect(page).to have_css("#errorExplanation")
      expect(page).to have_css(".letter_request", visible: true, count: 1)
      find(".letter_request input[name$='[name]']", visible: true).set("Outra")
      find("#submit").click
      expect_envio_aceito
      expect(Admissions::LetterRequest.exists?(@removida.id)).to be false
      expect(Admissions::LetterRequest.exists?(@outra.id)).to be true
    end
  end
end
