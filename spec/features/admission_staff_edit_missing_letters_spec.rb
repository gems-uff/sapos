# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #792: na lista de candidaturas, a edicao administrativa da candidatura
# que tem menos pedidos de carta do que o minimo do processo nao e gravada. O
# "Atualizar" nao fecha a edicao nem mostra mensagem, preenchido ou nao o
# pedido que falta: o servidor responde 500 ao iframe do envio
# (NoMethodError em FilledForm#prepare_missing_fields, ao renderizar de volta
# o pedido acrescentado em memoria por prepare_missing_letters).
#
# Os controles mostram que o defeito e do caminho das cartas: a mesma edicao
# grava sem cartas no processo, devolve a recusa do servidor por campo comum
# (o e-mail repetido de outra candidatura do mesmo processo, que o navegador
# nao confere) e grava quando a candidatura ja tem o pedido que o processo
# exige.
RSpec.describe "Edição da candidatura pela equipe: cartas abaixo do mínimo", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  before(:each) do
    login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
    template = create_admission_template("Inscricao", { "Apelido" => Admissions::FormField::STRING })
    @process = create_closed_admission_process(template, simple_url: "cartas-#{SecureRandom.hex(4)}")
    @phase = add_phase(@process, 1)
    @application = create_application(@process, name: "Ana", email: "ana@example.com", admission_phase: @phase)
    create_application(@process, name: "Bia", email: "bia@example.com", admission_phase: @phase)
  end

  def edit_div
    "#as_admissions__admission_applications-#{@application.id}-edit-div"
  end

  def abrir
    visit admission_applications_path(
      admission_process_id: @process.id, admission_phase_id: @phase.id, simple_view: "1"
    )
    within(find("tr", text: "Ana")) do
      find(".advanced-config").click
      find(".edit-override").click
    end
    expect(page).to have_selector(edit_div)
  end

  def atualizar
    within(find(edit_div).find(:xpath, "./ancestor::form")) do
      find("input[type='submit'][value='Atualizar']", visible: :all).click
    end
  end

  def trocar_email(email)
    find("#{edit_div} input[type=email][name='record[email]']").set(email)
  end

  context "sem cartas no processo" do
    before(:each) { abrir }

    it "controle: com e-mail novo e válido, o Atualizar grava e fecha a edição" do
      trocar_email("ana2@example.com")
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(@application.reload.email).to eq "ana2@example.com"
    end

    it "controle: recusado pelo e-mail repetido, o reenvio corrigido grava e fecha a edição" do
      trocar_email("bia@example.com")
      atualizar
      expect(page).to have_content("Email já existe")
      expect(page).to have_selector(edit_div)
      expect(@application.reload.email).to eq "ana@example.com"

      trocar_email("ana2@example.com")
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(@application.reload.email).to eq "ana2@example.com"
    end
  end

  context "com o processo exigindo uma carta" do
    before(:each) do
      letter_template = FactoryBot.create(
        :form_template, name: "Carta", template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
      )
      @process.update_columns(letter_template_id: letter_template.id, min_letters: 1, max_letters: 3)
    end

    it "controle: com o pedido de carta gravado, o Atualizar grava e fecha a edição" do
      FactoryBot.create(:letter_request, admission_application: @application, name: "Recomendador",
        email: "recomendador@example.com")
      abrir
      trocar_email("ana2@example.com")
      atualizar
      expect(page).to have_no_selector(edit_div)
      expect(@application.reload.email).to eq "ana2@example.com"
    end

    context "e a candidatura sem pedido de carta" do
      before(:each) { abrir }

      # O que a issue cobra e uma resposta na tela. Gravar abaixo do minimo ou
      # recusar com mensagem e decisao do conserto, e o exemplo aceita as duas.
      it "sem preencher o pedido que falta, o Atualizar fecha a edição ou mostra a recusa", pending: "issue #792" do
        expect(page).to have_css("#{edit_div} .letter_request", count: 1)
        atualizar
        expect(page).to have_no_selector(edit_div).or have_content("Não foi possível gravar candidatura")
      end

      it "preenchido o pedido que falta, o Atualizar grava e fecha a edição", pending: "issue #792" do
        within(find("#{edit_div} .letter_request")) do
          find("input[type=email]").set("recomendador@example.com")
          find("input[name$='[name]']").set("Recomendador")
        end
        atualizar
        expect(page).to have_no_selector(edit_div)
        expect(@application.letter_requests.reload.map(&:email)).to eq ["recomendador@example.com"]
      end
    end
  end
end
