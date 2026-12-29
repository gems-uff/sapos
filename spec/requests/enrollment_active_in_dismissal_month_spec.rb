# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O desligamento guarda mês e ano e vale pelo mês inteiro: a matrícula é ativa
# até o último dia do mês do desligamento e desligada a partir do dia 1 do mês
# seguinte. O dia que conta é o de Brasília: o banco guarda em UTC, onde a noite
# do último dia já é o mês seguinte.
RSpec.describe "Matrícula ativa no mês do desligamento", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  after(:each) { travel_back }

  before(:each) do
    @nivel = FactoryBot.create(:level)
    @desligada = FactoryBot.create(:enrollment, enrollment_number: "M-DESLIGADA", level: @nivel,
      admission_date: Date.new(2024, 3, 1))
    @ativa = FactoryBot.create(:enrollment, enrollment_number: "M-ATIVA", level: @nivel,
      admission_date: Date.new(2024, 3, 1))
    FactoryBot.create(:dismissal, enrollment: @desligada, date: Date.new(2026, 4, 1))
  end

  describe "o filtro de matrículas ativas" do
    before(:each) do
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-ativa@ic.uff.br", "Adm")
    end

    # As matrículas da lista filtrada por +situacao+ no instante dado.
    def listadas(situacao, ano, mes, dia, hora = 12)
      travel_to Time.zone.local(ano, mes, dia, hora)
      get enrollments_path(search: { active: situacao })
      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body).css("tr td.enrollment_number-column").map { |celula| celula.text.squish }.sort
    end

    it "dá a matrícula como ativa no mês anterior (controle)" do
      expect(listadas("active", 2026, 3, 31)).to eq(["M-ATIVA", "M-DESLIGADA"])
      expect(listadas("not_active", 2026, 3, 31)).to eq([])
    end

    it "dá a matrícula como ativa do dia 1 ao último dia do mês do desligamento" do
      expect(listadas("active", 2026, 4, 1)).to eq(["M-ATIVA", "M-DESLIGADA"])
      expect(listadas("active", 2026, 4, 30)).to eq(["M-ATIVA", "M-DESLIGADA"])
      expect(listadas("not_active", 2026, 4, 30)).to eq([])
    end

    it "dá a matrícula como ativa até a noite do último dia" do
      expect(listadas("active", 2026, 4, 30, 23)).to eq(["M-ATIVA", "M-DESLIGADA"])
      expect(listadas("not_active", 2026, 4, 30, 23)).to eq([])
    end

    it "dá a matrícula como desligada a partir do dia 1 do mês seguinte (controle)" do
      expect(listadas("active", 2026, 5, 1, 0)).to eq(["M-ATIVA"])
      expect(listadas("not_active", 2026, 5, 1, 0)).to eq(["M-DESLIGADA"])
    end
  end

  describe "as etapas atrasadas" do
    before(:each) do
      @etapa = FactoryBot.create(:phase)
      FactoryBot.create(:phase_duration, phase: @etapa, level: @nivel,
        deadline_semesters: 0, deadline_months: 1, deadline_days: 0)
    end

    def atrasadas_em(data)
      Enrollment.with_delayed_phases_on(data, [@etapa]).sort
    end

    it "contam a matrícula no mês anterior ao do desligamento (controle)" do
      expect(atrasadas_em(Date.new(2026, 3, 31))).to eq([@desligada.id, @ativa.id].sort)
    end

    it "contam a matrícula do dia 1 ao último dia do mês do desligamento" do
      expect(atrasadas_em(Date.new(2026, 4, 1))).to eq([@desligada.id, @ativa.id].sort)
      expect(atrasadas_em(Date.new(2026, 4, 30))).to eq([@desligada.id, @ativa.id].sort)
    end

    it "não contam a matrícula a partir do dia 1 do mês seguinte (controle)" do
      expect(atrasadas_em(Date.new(2026, 5, 1))).to eq([@ativa.id])
    end
  end
end
