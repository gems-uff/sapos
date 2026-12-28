# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O membro da comissão está com a edição aberta quando a candidatura é
# decidida, ou passa para outra fase. O servidor recusa o que ele grava em seguida, e a recusa tem de
# aparecer: a lista grava por um iframe oculto, onde uma resposta sem corpo não
# se vê, e em página inteira ela deixaria o navegador em branco. O que o
# servidor recusa, e de quem, está em
# spec/requests/admissions/admission_application_update_authorization_spec.rb.
RSpec.describe "Edição da candidatura pela comissão: gravação depois de decidida", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  before(:each) do
    template = create_admission_template("Inscricao", { "Apelido" => Admissions::FormField::STRING })
    @parecer = create_admission_template("Parecer", { "Nota" => Admissions::FormField::STRING })
    @process = create_closed_admission_process(template, simple_url: "decidida-#{SecureRandom.hex(4)}")
    @phase = add_phase(@process, 1, member_form: @parecer)
    @membro = professor_user("decidida-membro@ic.uff.br")
    add_committee(@phase, [@membro])
    @application = create_application(@process, name: "Ana", admission_phase: @phase)
    @phase.create_pendencies_for_candidate(@application)
    login_as(@membro)
  end

  def edit_div
    "#as_admissions__admission_applications-#{@application.id}-edit-div"
  end

  def abrir_na_lista
    visit admission_applications_path(
      admission_process_id: @process.id, admission_phase_id: @phase.id, simple_view: "1"
    )
    within(find("tr", text: "Ana")) { find("a.edit:has(i.fa-pencil)").click }
  end

  def abrir_em_pagina_inteira
    visit edit_admission_application_path(@application)
  end

  def dar_nota_e_atualizar
    within(edit_div) { fill_in "Nota", with: "9" }
    yield if block_given?
    within(find(edit_div).find(:xpath, "./ancestor::form")) do
      find("input[type='submit'][value='Atualizar']", visible: :all).click
    end
  end

  def notas_gravadas
    @application.evaluations.reload.flat_map { |avaliacao| avaliacao.filled_form.fields.pluck(:value) }
  end

  def passar_de_fase
    seguinte = add_phase(@process, 2, member_form: @parecer)
    add_committee(seguinte, [@membro])
    @application.update!(admission_phase: seguinte)
    seguinte.create_pendencies_for_candidate(@application)
    seguinte
  end

  # A aba aberta antes da decisão ainda mostra o link de edição.
  it "a edição aberta na lista depois de decidida só oferece a saída" do
    visit admission_applications_path(
      admission_process_id: @process.id, admission_phase_id: @phase.id, simple_view: "1"
    )
    expect(page).to have_selector("tr.record a.edit")
    @application.update!(status: Admissions::AdmissionApplication::APPROVED)
    find("tr.record a.edit").click

    within(find(".as_form.update", text: "Acesso inválido")) do
      expect(page).to have_no_button("Atualizar")
      click_link "Cancelar"
    end

    expect(page).to have_no_selector(".as_form.update")
    expect(page).to have_selector("tr.record", text: "Ana")
  end

  # A fase não tem ficha nem parecer e não deixa editar o candidato: a edição
  # abre só para leitura.
  it "a edição aberta sem nada para preencher só oferece a saída" do
    gestor = create_confirmed_user([FactoryBot.create(:role_administrador)], "decidida-gestor@ic.uff.br", "Gestor")
    @phase = add_phase(@process, 2)
    add_committee(@phase, [gestor])
    @application.update!(admission_phase: @phase)
    login_as(gestor)
    abrir_na_lista

    within(find(".as_form.update", text: "Fase atual")) do
      expect(page).to have_no_button("Atualizar")
      click_link "Cancelar"
    end

    expect(page).to have_no_selector(".as_form.update")
    expect(page).to have_selector("tr.record", text: "Ana")
  end

  { "na lista" => :abrir_na_lista, "em página inteira" => :abrir_em_pagina_inteira }.each do |onde, abrir|
    context "com a edição aberta #{onde}" do
      it "diz por que não gravou, e não grava" do
        send(abrir)
        dar_nota_e_atualizar { @application.update!(status: Admissions::AdmissionApplication::APPROVED) }

        expect(page).to have_content(
          I18n.t("activerecord.errors.models.admissions/admission_application.update_not_allowed")
        )
        expect(notas_gravadas).to be_empty
      end

      it "a edição recusada não oferece gravar de novo, e fecha pelo Cancelar" do
        send(abrir)
        dar_nota_e_atualizar { @application.update!(status: Admissions::AdmissionApplication::APPROVED) }

        within(find(".as_form.update", text: "Acesso inválido")) do
          expect(page).to have_no_button("Atualizar")
          click_link "Cancelar"
        end

        expect(page).to have_no_selector(".as_form.update")
        expect(page).to have_selector("tr.record", text: "Ana")
      end

      it "depois que a candidatura passa de fase, diz por que não gravou, e a edição que volta grava na fase nova" do
        send(abrir)
        seguinte = nil
        dar_nota_e_atualizar { seguinte = passar_de_fase }

        expect(page).to have_content(
          I18n.t("activerecord.errors.models.admissions/admission_application.update_closed_form")
        )
        expect(notas_gravadas).to be_empty
        expect(find(edit_div)).to have_field("Nota", with: "", count: 1)

        dar_nota_e_atualizar

        expect(page).to have_no_selector(edit_div)
        expect(notas_gravadas.compact).to eq(["9"])
        expect(@application.evaluations.find { |a| a.filled_form.is_filled }.admission_phase).to eq(seguinte)
      end

      it "controle: grava enquanto a candidatura não foi decidida" do
        send(abrir)
        dar_nota_e_atualizar

        expect(page).to have_no_selector(edit_div)
        expect(notas_gravadas).to eq(["9"])
      end
    end
  end
end
