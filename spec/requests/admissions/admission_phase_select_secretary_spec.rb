# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A secretaria gerencia os processos seletivos, as fases do processo e os
# rankings do processo. Os três formulários escolhem a fase pelo record_select
# de admission_phases: ela usa o seletor, e só ele. A configuração das fases
# continua com a coordenação e o administrador (issue #816).
#
# A recusa se julga pelo banco e pela exceção do cancancan, que fora de IP
# local sobe inteira (ver RouteProbe::REMOTE_ADDR).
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

  it "a secretaria recebe as fases no seletor" do
    sign_in_as(:role_secretaria)
    expect(options_offered).to eq(["Fase Escolhida"])
  end

  it "o seletor da secretaria traz só o nome da fase" do
    sign_in_as(:role_secretaria)
    get browse_admission_phases_path, params: { search: "Fase" }, xhr: true
    items = Nokogiri::HTML(response.body).css("li.record").to_h { |item| [item["id"], item.text.squish] }
    expect(items).to eq({ "rs#{@phase.id}" => "Fase Escolhida" })
  end

  screens = {
    "lista as fases" => -> { [:get, admission_phases_path] },
    "abre a busca de fases" => -> { [:get, show_search_admission_phases_path] },
    "vê a ficha da fase" => -> { [:get, admission_phase_path(@phase)] },
    "abre o cadastro de fase nova" => -> { [:get, new_admission_phase_path] },
    "cria fase" => -> { [:post, admission_phases_path, { record: { name: "Outra" } }] },
    "copia a fase" => -> { [:post, duplicate_admission_phase_path(@phase)] },
    "abre a edição da fase" => -> { [:get, edit_admission_phase_path(@phase)] },
    "altera a fase" => -> { [:patch, admission_phase_path(@phase), { record: { name: "Trocada" } }] },
    "exclui a fase" => -> { [:delete, admission_phase_path(@phase)] },
  }

  screens.each do |action, request|
    it "a secretaria não #{action}" do
      sign_in_as(:role_secretaria)
      verb, path, params = instance_exec(&request)
      expect do
        process(verb, path, params: params || {}, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR })
      end.to raise_error(CanCan::AccessDenied)
      expect(Admissions::AdmissionPhase.pluck(:id, :name)).to eq([[@phase.id, "Fase Escolhida"]])
    end
  end

  { role_secretaria: 0, role_coordenacao: 1 }.each do |role, links|
    it "#{role} vê #{links} link para Fases no menu" do
      sign_in_as(role)
      get admission_processes_path
      expect(Nokogiri::HTML(response.body).css("a[href='#{admission_phases_path}']").size).to eq(links)
    end
  end
end
