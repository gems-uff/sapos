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
end
