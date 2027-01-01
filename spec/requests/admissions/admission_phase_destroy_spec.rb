# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Excluir a fase no cadastro de Fases levava junto as candidaturas que estavam
# nela e as avaliações e os resultados dela. Aqui a avaliação e o resultado em
# branco também barram; tirar a fase do edital só conta os preenchidos
# (admission_process_phase_removal_spec.rb).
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

  it "com tudo o que barra e o que não barra, conta os registros que barram e não apaga nada" do
    other = FactoryBot.create(:admission_process, name: "Outro")
    applications = [apply(@phase, status: Admissions::AdmissionApplication::REPROVED), apply(@phase, process: other)]
    past = apply(nil)
    [*applications, past].each { |application| fill(:admission_phase_evaluation, application) }
    fill(:admission_phase_result, past, is_filled: false)
    FactoryBot.create(:admission_phase_committee, admission_phase: @phase)
    FactoryBot.create(:admission_pendency, admission_phase: @phase, admission_application: past)
    FactoryBot.create(:admission_process_ranking, admission_process: @process.reload, admission_phase: @phase)

    expect_refusal("A fase não pode ser removida porque tem 2 candidaturas, 3 avaliações e 1 resultado.")
  end

  it "com candidaturas nela, lista só as candidaturas" do
    2.times { apply(@phase) }

    expect_refusal("A fase não pode ser removida porque tem 2 candidaturas.")
  end

  it "com uma candidatura e três avaliações dela, conta cada avaliação" do
    application = apply(@phase)
    3.times { fill(:admission_phase_evaluation, application) }

    expect_refusal("A fase não pode ser removida porque tem 1 candidatura e 3 avaliações.")
  end

  { "avaliação" => :admission_phase_evaluation, "resultado" => :admission_phase_result }.each do |name, factory|
    { "enviado" => true, "em branco" => false }.each do |state, is_filled|
      it "só com #{name} de formulário #{state}, de candidatura que já passou por ela, recusa" do
        fill(factory, apply(FactoryBot.create(:admission_phase, name: "Prova")), is_filled: is_filled)

        expect_refusal("A fase não pode ser removida porque tem 1 #{name}.")
      end
    end
  end

  it "com dois resultados, recusa no plural, mesmo fora de qualquer edital" do
    @link.destroy!
    2.times { fill(:admission_phase_result, apply(nil)) }

    expect_refusal("A fase não pode ser removida porque tem 2 resultados.")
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

  it "sem uso, com comitê, pendência e ranking do edital, exclui, e o ranking fica sem fase" do
    FactoryBot.create(:admission_phase_committee, admission_phase: @phase)
    FactoryBot.create(:admission_pendency, admission_phase: @phase, admission_application: apply(nil))
    ranking = FactoryBot.create(:admission_process_ranking, admission_process: @process.reload, admission_phase: @phase)
    destroy_phase

    expect(phase_exists?).to be(false)
    expect([Admissions::AdmissionPhaseCommittee, Admissions::AdmissionPendency].map(&:count)).to eq([0, 0])
    expect(ranking.reload.admission_phase_id).to be_nil
  end

  it "exclui a cópia da fase em uso" do
    apply(@phase)
    copy = @phase.dup
    copy.save!

    expect(copy.destroy).to be_truthy
    expect(phase_exists?).to be(true)
  end
end
