# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Os avisos que uma prorrogacao gravada manda. Os specs que criam prorrogacao
# usam matricula sem orientador, entao o laco do aviso a cada orientador nunca
# rodava na suite: o mutant mostrou que o corpo dele podia virar `raise`, ou
# sumir, sem que nada falhasse.
RSpec.describe Deferral, "avisos ao gravar", type: :model do
  before(:each) do
    @enviados = []
    allow(Notifier).to receive(:send_emails) do |notifications:|
      @enviados.concat(notifications)
      nil
    end
    level = FactoryBot.create(:level)
    phase = FactoryBot.build(:phase)
    phase.phase_durations.build(phase: phase, level: level, deadline_semesters: 8)
    phase.save!
    student = FactoryBot.create(:student, email: "aluno@example.com")
    @enrollment = FactoryBot.create(:enrollment, level: level, student: student)
    @deferral_type = FactoryBot.create(:deferral_type, phase: phase)
  end

  # Orientacao exige credenciamento vigente do professor no nivel da matricula.
  def orientador(email, principal: true)
    professor = FactoryBot.create(:professor, email: email)
    FactoryBot.create(:advisement_authorization, professor: professor, level: @enrollment.level, end_date: nil)
    professor.advisement_authorizations.reload
    FactoryBot.create(:advisement, enrollment: @enrollment, professor: professor, main_advisor: principal)
    @enrollment.advisements.reload
    professor
  end

  # So os avisos da prorrogacao: criar a orientacao ja manda o dela.
  def gravar_prorrogacao
    @enviados.clear
    Deferral.create!(enrollment: @enrollment, deferral_type: @deferral_type, approval_date: Date.current)
  end

  it "avisa o aluno e cada orientador, um e-mail para cada um" do
    orientador("principal@example.com")
    orientador("coorientador@example.com", principal: false)

    gravar_prorrogacao

    expect(@enviados.map { |e| e[:to] })
      .to contain_exactly("aluno@example.com", "principal@example.com", "coorientador@example.com")
  end

  it "manda ao orientador o texto do orientador, com o nome do aluno" do
    orientador("orientador@example.com")

    gravar_prorrogacao

    para_orientador = @enviados.find { |e| e[:to] == "orientador@example.com" }
    expect(para_orientador[:subject]).to eq(I18n.t("notifications.deferral.email_to_advisor.subject"))
    expect(para_orientador[:body]).to include(@enrollment.student.name)
  end

  it "avisa só o aluno quando a matrícula não tem orientador" do
    gravar_prorrogacao

    expect(@enviados.map { |e| e[:to] }).to eq(["aluno@example.com"])
  end
end
