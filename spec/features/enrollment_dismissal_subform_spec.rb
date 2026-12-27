# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# Desligamento pelo subformulário da edição da matrícula, comparado com a tela
# de Desligamentos (issue #291).
#
# Na linha nova do subformulário o select do motivo não leva `required`, e o
# active_scaffold decide se a linha foi preenchida ignorando os campos de data
# (attributes_hash_is_empty? pula os multiparâmetros date(1i), date(2i),
# date(3i)). Com só a data escolhida, a linha conta como vazia: nenhum
# desligamento é montado, a matrícula grava, o formulário fecha como sucesso e
# nada avisa. Na tela de Desligamentos o mesmo select é `required` e o
# navegador barra o envio.
RSpec.describe "Desligamento pela edição da matrícula", type: :feature, js: true do
  let!(:role_adm) { FactoryBot.create(:role_administrador) }
  let!(:user) { create_confirmed_user([role_adm]) }
  let!(:level) { FactoryBot.create(:level, name: "Doutorado") }
  let!(:enrollment_status) { FactoryBot.create(:enrollment_status, name: "Regular") }
  let!(:student) { FactoryBot.create(:student, name: "Ana") }
  let(:admission_date) { (YearSemester.current.semester_begin - 3.years).beginning_of_month }
  let!(:enrollment) do
    FactoryBot.create(
      :enrollment, enrollment_number: "M01", student: student, level: level,
      enrollment_status: enrollment_status, admission_date: admission_date
    )
  end
  let!(:dismissal_reason) { FactoryBot.create(:dismissal_reason, name: "Titulação") }

  let(:subform) { "#as_enrollments-#{enrollment.id}-dismissal-subform" }

  def open_enrollment_edit
    login_as(user)
    visit "/enrollments"
    find("#as_enrollments-edit-#{enrollment.id}-link").click
    wait_for_ajax
    expect(page).to have_css(subform)
  end

  def fill_dismissal_subform(date: nil, reason: nil, obs: nil)
    within(subform) do
      select_month_year_i("record_dismissal_date", date) if date
      find("select.dismissal_reason-input").find(:option, text: reason).select_option if reason
      find("textarea.obs-input").fill_in(with: obs) if obs
    end
  end

  def open_dismissal_create
    login_as(user)
    visit "/dismissals"
    click_link_and_wait "Adicionar"
    fill_record_select("enrollment_", "enrollments", "M01")
  end

  def create_active_scholarship
    sponsor = FactoryBot.create(:sponsor)
    scholarship = FactoryBot.create(
      :scholarship, level: level, sponsor: sponsor,
      start_date: 3.years.ago, end_date: 2.years.from_now
    )
    FactoryBot.create(
      :scholarship_duration, enrollment: enrollment, scholarship: scholarship,
      start_date: 1.year.ago, end_date: 1.year.from_now
    )
  end

  describe "pelo subformulário da matrícula" do
    it "grava o desligamento com data e motivo" do
      open_enrollment_edit
      fill_dismissal_subform(date: Date.current, reason: dismissal_reason.name)
      click_button_and_wait "Atualizar"

      expect(page).to have_no_css(".as_form")
      expect(enrollment.reload.dismissal).to have_attributes(
        date: Date.current.beginning_of_month, dismissal_reason: dismissal_reason
      )
    end

    it "grava a nova data de um desligamento existente" do
      FactoryBot.create(
        :dismissal, enrollment: enrollment, dismissal_reason: dismissal_reason,
        date: Date.current.beginning_of_month - 2.months
      )
      open_enrollment_edit
      fill_dismissal_subform(date: Date.current)
      click_button_and_wait "Atualizar"

      expect(page).to have_no_css(".as_form")
      expect(enrollment.reload.dismissal.date).to eq(Date.current.beginning_of_month)
    end

    it "recusa com o motivo quando a bolsa da matrícula continua depois do mês" do
      create_active_scholarship
      open_enrollment_edit
      fill_dismissal_subform(date: Date.current, reason: dismissal_reason.name)
      click_button_and_wait "Atualizar"

      expect(page).to have_css(
        ".as_form .errorExplanation",
        text: "possui uma bolsa que continua depois do mês do desligamento"
      )
      expect(Dismissal.where(enrollment: enrollment)).to be_empty
    end

    it "recusa com o motivo quando falta a data" do
      open_enrollment_edit
      fill_dismissal_subform(reason: dismissal_reason.name)
      click_button_and_wait "Atualizar"

      expect(page).to have_css(".as_form .errorExplanation", text: "Data não pode ficar em branco")
      expect(Dismissal.where(enrollment: enrollment)).to be_empty
    end

    # Controle do exemplo seguinte: o mesmo motivo em branco, com a observação
    # preenchida, faz a linha deixar de contar como vazia, e a validação do
    # desligamento aparece.
    it "recusa com o motivo quando falta o motivo e há observação" do
      open_enrollment_edit
      fill_dismissal_subform(date: Date.current, obs: "Observação")
      click_button_and_wait "Atualizar"

      expect(page).to have_css(
        ".as_form .errorExplanation",
        text: "Motivo do Desligamento não pode ficar em branco"
      )
      expect(Dismissal.where(enrollment: enrollment)).to be_empty
    end

    it "avisa quando só a data foi escolhida", pending: "issue #291" do
      open_enrollment_edit
      fill_dismissal_subform(date: Date.current)
      click_button_and_wait "Atualizar"

      expect(page).to have_css(
        ".as_form .errorExplanation",
        text: "Motivo do Desligamento não pode ficar em branco"
      )
      expect(Dismissal.where(enrollment: enrollment)).to be_empty
    end
  end

  describe "pela tela de Desligamentos" do
    it "o navegador exige o motivo antes de enviar" do
      open_dismissal_create
      within("#as_dismissals-create--form") { select_month_year_i("record_date", Date.current) }
      click_button "Salvar"

      expect(page).to have_css("#as_dismissals-create--form")
      expect(find("#record_dismissal_reason_")[:required]).to be_truthy
      expect(
        page.evaluate_script("document.getElementById('record_dismissal_reason_').validity.valueMissing")
      ).to be true
      expect(Dismissal.where(enrollment: enrollment)).to be_empty
    end

    it "recusa com o motivo quando a bolsa da matrícula continua depois do mês" do
      create_active_scholarship
      open_dismissal_create
      within("#as_dismissals-create--form") do
        find(:select, "record_dismissal_reason_").find(:option, text: dismissal_reason.name).select_option
        select_month_year_i("record_date", Date.current)
      end
      click_button_and_wait "Salvar"

      expect(page).to have_css(
        ".as_form .errorExplanation",
        text: "possui uma bolsa que continua depois do mês do desligamento"
      )
      expect(Dismissal.where(enrollment: enrollment)).to be_empty
    end
  end
end
