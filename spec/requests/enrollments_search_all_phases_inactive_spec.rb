# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# "Todas", na busca de matrículas por etapa realizada, percorre as etapas do
# nível sem olhar se estão ativas (Enrollment.with_all_phases_accomplished_on).
# A desativada não é oferecida em Realizações de Etapas, então a matrícula que
# concluiu as demais não tem como entrar na busca.
RSpec.describe "Busca por todas as etapas realizadas com etapa desativada", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-todas-etapas@ic.uff.br", "Adm")
    @nivel = FactoryBot.create(:level)
    @ativa = nova_etapa
    @desativada = nova_etapa
    @concluiu = nova_matricula("M-CONCLUIU")
    @nao = nova_matricula("M-NAO")
    concluir(@concluiu, @ativa)
  end

  def nova_etapa
    etapa = FactoryBot.create(:phase)
    FactoryBot.create(:phase_duration, phase: etapa, level: @nivel)
    etapa.reload
  end

  def nova_matricula(numero)
    FactoryBot.create(:enrollment, enrollment_number: numero, level: @nivel, admission_date: Date.new(2020, 1, 1))
  end

  def concluir(matricula, etapa)
    FactoryBot.create(:accomplishment, enrollment: matricula, phase: etapa, conclusion_date: Date.new(2020, 2, 1))
  end

  def com_todas_as_etapas
    get enrollments_path, params: {
      search: { accomplishments: { phase: "all", year: "2021", month: "1", day: "1" } },
    }
    expect(response).to have_http_status(:ok)
    %w[M-CONCLUIU M-NAO].select { |numero| response.body.include?(numero) }
  end

  it "não traz a matrícula com etapa ativa por concluir (controle)" do
    expect(com_todas_as_etapas).to eq([])
  end

  it "traz a que concluiu todas, inclusive a desativada (controle)" do
    concluir(@concluiu, @desativada)
    @desativada.update!(active: false)
    expect(com_todas_as_etapas).to eq(["M-CONCLUIU"])
  end

  it "não troca a etapa ativa pela desativada já concluída (controle)" do
    concluir(@nao, @desativada)
    @desativada.update!(active: false)
    expect(com_todas_as_etapas).not_to include("M-NAO")
  end

  it "traz a que concluiu as ativas, sem exigir a desativada", pending: "issue #827" do
    @desativada.update!(active: false)
    expect(com_todas_as_etapas).to eq(["M-CONCLUIU"])
  end
end
