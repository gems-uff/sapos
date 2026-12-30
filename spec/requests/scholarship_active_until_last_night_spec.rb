# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A bolsa é ativa até o último dia do mês do seu fim, que é a Data de
# Encerramento, se houver, ou a data limite (scholarship_closing_month_spec.rb).
# O dia que conta nos filtros de bolsa ativa é o de Brasília, como em
# ScholarshipDuration#active?: em UTC, a noite do último dia já é o mês seguinte.
RSpec.describe "Filtros de bolsa ativa na virada do mês", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  after(:each) { travel_back }

  # Três alocações desde janeiro de 2026: duas terminam em abril, uma pela data
  # limite e outra pelo encerramento, e a terceira segue até dezembro.
  before(:each) do
    @nivel = FactoryBot.create(:level)
    @alocacoes = {
      "LIMITE-ABRIL" => alocar("LIMITE-ABRIL", limite: Date.new(2026, 4, 1)),
      "ENCERRADA-ABRIL" => alocar("ENCERRADA-ABRIL", limite: Date.new(2026, 12, 1), encerramento: Date.new(2026, 4, 1)),
      "ATE-DEZEMBRO" => alocar("ATE-DEZEMBRO", limite: Date.new(2026, 12, 1)),
    }
  end

  def alocar(numero, limite:, encerramento: nil)
    bolsa = FactoryBot.create(:scholarship, level: @nivel,
      start_date: Date.new(2026, 1, 1), end_date: Date.new(2027, 12, 1))
    matricula = FactoryBot.create(:enrollment, enrollment_number: numero, level: @nivel,
      admission_date: Date.new(2026, 1, 1))
    FactoryBot.create(:scholarship_duration, scholarship: bolsa, enrollment: matricula,
      start_date: Date.new(2026, 1, 1), end_date: limite, cancel_date: encerramento)
  end

  # Os ids das linhas da lista em +caminho+, filtrada por +busca+.
  def linhas(caminho, busca)
    get caminho, params: { search: busca }
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body).css("tr.record[data-refresh]").map { |linha| linha["data-refresh"].to_i }
  end

  # O que a lista mostra com o filtro nas duas posições, no instante dado.
  def filtradas(instante)
    travel_to instante
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-bolsa-ativa@ic.uff.br", "Adm")
    [ativas, inativas].map { |busca| linhas(caminho, busca).map { |id| registros.key(id) }.sort }
  end

  todas = ["ATE-DEZEMBRO", "ENCERRADA-ABRIL", "LIMITE-ABRIL"]

  shared_examples "filtro que vale até o fim do último dia do mês" do
    it "dá a bolsa como ativa ao meio-dia do último dia (controle)" do
      expect(filtradas(Time.zone.local(2026, 4, 30, 12))).to eq([todas, []])
    end

    it "dá a bolsa como ativa às 22h do último dia" do
      expect(filtradas(Time.zone.local(2026, 4, 30, 22))).to eq([todas, []])
    end

    it "dá a bolsa como inativa a partir da meia-noite do dia 1 (controle)" do
      expect(filtradas(Time.zone.local(2026, 5, 1, 0, 30))).to eq([["ATE-DEZEMBRO"], todas - ["ATE-DEZEMBRO"]])
    end
  end

  describe "a lista de alocações de bolsa" do
    let(:caminho) { scholarship_durations_path }
    let(:ativas) { { active: "active" } }
    let(:inativas) { { active: "not_active" } }
    let(:registros) { @alocacoes.transform_values(&:id) }

    it_behaves_like "filtro que vale até o fim do último dia do mês"
  end

  describe "o filtro \"Possui bolsa?\"" do
    let(:ativas) { { scholarship_durations_active: "1" } }
    let(:inativas) { { scholarship_durations_active: "0" } }

    # O id de um registro por matrícula, o que o bloco devolve para ela.
    def por_matricula
      @alocacoes.transform_values { |alocacao| yield(alocacao.enrollment).id }
    end

    describe "das matrículas" do
      let(:caminho) { enrollments_path }
      let(:registros) { por_matricula(&:itself) }

      it_behaves_like "filtro que vale até o fim do último dia do mês"
    end

    describe "das inscrições em disciplinas" do
      let(:caminho) { class_enrollments_path }
      let!(:registros) { por_matricula { |matricula| FactoryBot.create(:class_enrollment, enrollment: matricula) } }

      it_behaves_like "filtro que vale até o fim do último dia do mês"
    end

    describe "dos pedidos de inscrição" do
      let(:caminho) { enrollment_requests_path }
      let!(:registros) { por_matricula { |matricula| FactoryBot.create(:enrollment_request, enrollment: matricula) } }

      it_behaves_like "filtro que vale até o fim do último dia do mês"
    end

    describe "das disciplinas dos pedidos de inscrição" do
      let(:caminho) { class_enrollment_requests_path }
      let!(:registros) do
        por_matricula do |matricula|
          FactoryBot.create(:class_enrollment_request, course_class: FactoryBot.create(:course_class),
            enrollment_request: FactoryBot.create(:enrollment_request, enrollment: matricula))
        end
      end

      it_behaves_like "filtro que vale até o fim do último dia do mês"
    end
  end
end
