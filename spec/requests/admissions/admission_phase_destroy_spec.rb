# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Excluir a fase no cadastro de Fases levava junto as candidaturas que estavam
# nela e os pareceres e resultados dados nela.
RSpec.describe "Excluir uma fase no cadastro de Fases", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_coordenacao)], "coord.fase@ic.uff.br", "Coord")
    @process = FactoryBot.create(:admission_process, name: "Edital")
    @phase = FactoryBot.create(:admission_phase, name: "Entrevista")
    @link = FactoryBot.create(:admission_process_phase, admission_process: @process, admission_phase: @phase)
  end

  def apply(phase, process: @process, **attrs)
    email = "candidatura-#{SecureRandom.hex(3)}@example.com"
    FactoryBot.create(:admission_application, admission_process: process, admission_phase: phase, email: email, **attrs)
  end

  def destroy_phase
    delete admission_phase_path(@phase), xhr: true
  end

  def phase_exists?
    Admissions::AdmissionPhase.exists?(@phase.id)
  end

  def fill(factory, application, is_filled: true)
    form = FactoryBot.create(:filled_form, is_filled: is_filled)
    FactoryBot.create(factory, admission_phase: @phase, admission_application: application, filled_form: form)
  end

  # Tudo o que a exclusão da fase alcança, e o rastro dela no histórico.
  def stored
    [
      Admissions::AdmissionPhase, Admissions::AdmissionApplication, Admissions::AdmissionPhaseEvaluation,
      Admissions::AdmissionPhaseResult, Admissions::AdmissionPendency, Admissions::AdmissionProcessPhase,
      Admissions::AdmissionPhaseCommittee, Admissions::AdmissionProcessRanking, Admissions::FilledForm,
    ].to_h { |model| [model.name, model.order(:id).map(&:attributes)] }
      .merge("versões" => PaperTrail::Version.where("item_type LIKE 'Admissions::%'").count)
  end

  def expect_refusal(*messages)
    before = stored
    destroy_phase
    expect(stored).to eq(before)
    expect(CGI.unescapeHTML(response.body)).to include(*messages)
  end

  it "sem uso, exclui (controle)" do
    @link.destroy!
    destroy_phase

    expect(phase_exists?).to be(false)
  end

  it "com candidatura nela, recusa, e a candidatura continua na fase" do
    application = apply(@phase)
    destroy_phase

    expect(Admissions::AdmissionApplication.where(id: application.id).pluck(:admission_phase_id)).to eq([@phase.id])
    expect(phase_exists?).to be(true)
  end

  it "com candidatura nela, diz a fase e quantas são, contando a já decidida, e não apaga nada" do
    exam = FactoryBot.create(:admission_phase, name: "Prova")
    apply(@phase, status: Admissions::AdmissionApplication::REPROVED)
    application = apply(@phase, process: FactoryBot.create(:admission_process, name: "Outro"))
    [@phase, exam].each { |phase| FactoryBot.create(:admission_phase_committee, admission_phase: phase) }
    FactoryBot.create(:admission_pendency, admission_phase: @phase, admission_application: application)
    fill(:admission_phase_evaluation, application)
    fill(:admission_phase_result, application, is_filled: false)
    FactoryBot.create(:admission_process_ranking, admission_process: @process.reload, admission_phase: @phase)

    expect_refusal("Não é possível excluir a fase Entrevista: há 2 candidaturas nela.")
    expect(response.body).not_to include("passou por ela", "passaram por ela")
  end

  { "parecer" => :admission_phase_evaluation, "resultado" => :admission_phase_result }.each do |name, factory|
    it "só com #{name} preenchido, de candidatura que já passou por ela, recusa" do
      fill(factory, apply(FactoryBot.create(:admission_phase, name: "Prova")))

      expect_refusal("Não é possível excluir a fase Entrevista: 1 candidatura que já passou por ela tem parecer")
      expect(response.body).not_to include("candidatura nela")
    end
  end

  it "recusa também a fase que já não está em edital nenhum" do
    @link.destroy!
    fill(:admission_phase_result, apply(nil))

    expect_refusal("1 candidatura que já passou por ela tem parecer")
  end

  it "conta cada candidatura uma vez, separando a que está na fase da que passou por ela" do
    fill(:admission_phase_result, apply(@phase))
    exam = FactoryBot.create(:admission_phase, name: "Prova")
    2.times do
      application = apply(exam)
      fill(:admission_phase_evaluation, application)
      fill(:admission_phase_result, application)
    end

    expect_refusal("há 1 candidatura nela", "2 candidaturas que já passaram por ela têm parecer")
  end

  it "com parecer e resultado não preenchidos, exclui, e a candidatura fica" do
    application = apply(FactoryBot.create(:admission_phase, name: "Prova"))
    fill(:admission_phase_evaluation, application, is_filled: false)
    fill(:admission_phase_result, application, is_filled: false)
    destroy_phase

    expect(phase_exists?).to be(false)
    expect(Admissions::AdmissionApplication.exists?(application.id)).to be(true)
    expect(application.evaluations.reload + application.results.reload).to be_empty
  end

  it "ligada a edital sem candidatura nela, exclui, e a ligação sai junto" do
    exam = FactoryBot.create(:admission_phase, name: "Prova")
    exam_link = FactoryBot.create(:admission_process_phase, admission_process: @process, admission_phase: exam)
    application = apply(exam)
    fill(:admission_phase_result, application).update!(admission_phase: exam)
    destroy_phase

    expect(phase_exists?).to be(false)
    expect(Admissions::AdmissionProcessPhase.pluck(:id)).to eq([exam_link.id])
    expect(application.reload.admission_phase).to eq(exam)
  end

  it "exclui a cópia da fase em uso" do
    apply(@phase)
    copy = @phase.dup
    copy.save!

    expect(copy.destroy).to be_truthy
    expect(phase_exists?).to be(true)
  end
end
