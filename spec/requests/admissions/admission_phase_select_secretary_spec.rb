# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A secretaria gerencia os processos seletivos, as fases do processo e os
# rankings do processo. Os três formulários escolhem a fase pelo record_select
# de admission_phases, cujo browse lhe é negado.
RSpec.describe "Seletor de fase para a secretaria", type: :request do
  before(:each) do
    @phase = FactoryBot.create(:admission_phase, name: "Fase Escolhida")
    template = create_admission_template("Inscricao", { "campo" => Admissions::FormField::STRING })
    @process = create_closed_admission_process(template, simple_url: "seletor-fase")
  end

  def sign_in_as(role)
    sign_in create_confirmed_user([FactoryBot.create(role)], "seletor.fase@ic.uff.br", "Gestao")
  end

  def options_offered
    get browse_admission_phases_path, params: { search: "Fase" }, xhr: true
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body).css("li.record").map { |item| item.text.strip }
  end

  it "a coordenação recebe as fases no seletor (controle)" do
    sign_in_as(:role_coordenacao)
    expect(options_offered).to eq(["Fase Escolhida"])
  end

  it "o formulário da secretaria oferece o seletor de fase (controle)" do
    sign_in_as(:role_secretaria)
    get new_admission_process_phase_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(browse_admission_phases_path)
  end

  it "a secretaria grava a fase do processo quando o id chega (controle)" do
    sign_in_as(:role_secretaria)
    post admission_process_phases_path, params: { record: {
      order: 1, admission_process: @process.id.to_s, admission_phase: @phase.id.to_s,
      start_date: "01/03/2026", end_date: "02/03/2026",
    } }
    expect(@process.phases.reload.map(&:admission_phase)).to eq([@phase])
  end

  it "a secretaria recebe as fases no seletor", pending: "issue #816" do
    sign_in_as(:role_secretaria)
    expect(options_offered).to eq(["Fase Escolhida"])
  end
end
