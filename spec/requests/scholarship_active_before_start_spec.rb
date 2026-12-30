# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A bolsa é ativa do mês do início ao mês do fim, como em
# ScholarshipDuration#active?. Os filtros de bolsa ativa não olham o início: a
# alocação cadastrada para começar em mês futuro já aparece como ativa.
#
# As datas são conferidas ao meio-dia, longe da virada do dia, que é assunto da
# issue #833.
RSpec.describe "Filtros de bolsa ativa antes do início da bolsa", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  after(:each) { travel_back }

  before(:each) do
    @nivel = FactoryBot.create(:level)
    @alocacoes = {
      "DESDE-JANEIRO" => alocar("DESDE-JANEIRO", inicio: Date.new(2026, 1, 1)),
      "SO-EM-AGOSTO" => alocar("SO-EM-AGOSTO", inicio: Date.new(2026, 8, 1)),
    }
  end

  def alocar(numero, inicio:)
    bolsa = FactoryBot.create(:scholarship, level: @nivel,
      start_date: Date.new(2026, 1, 1), end_date: Date.new(2027, 12, 1))
    matricula = FactoryBot.create(:enrollment, enrollment_number: numero, level: @nivel,
      admission_date: Date.new(2026, 1, 1))
    FactoryBot.create(:scholarship_duration, scholarship: bolsa, enrollment: matricula,
      start_date: inicio, end_date: Date.new(2026, 12, 1))
  end

  # As alocações, pelo nome, que a lista filtrada por +busca+ mostra ao meio-dia
  # de +dia+.
  def filtradas(busca, dia)
    travel_to dia.in_time_zone.change(hour: 12)
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-bolsa-futura@ic.uff.br", "Adm")
    get caminho, params: { search: busca }
    expect(response).to have_http_status(:ok)
    linhas = Nokogiri::HTML(response.body).css("tr.record[data-refresh]")
    linhas.map { |linha| registros.key(linha["data-refresh"].to_i) }.sort
  end

  shared_examples "filtro que conta a bolsa a partir do início" do
    it "dá como ativas as duas desde o dia 1 do mês do início (controle)" do
      expect(filtradas(ativas, Date.new(2026, 8, 1))).to eq(["DESDE-JANEIRO", "SO-EM-AGOSTO"])
    end

    it "não dá como ativa a que ainda não começou", pending: "issue #848" do
      expect(filtradas(ativas, Date.new(2026, 7, 15))).to eq(["DESDE-JANEIRO"])
    end
  end

  describe "a lista de alocações de bolsa" do
    let(:caminho) { scholarship_durations_path }
    let(:ativas) { { active: "active" } }
    let(:registros) { @alocacoes.transform_values(&:id) }

    it_behaves_like "filtro que conta a bolsa a partir do início"

    it "o modelo não dá como ativa a que ainda não começou (controle)" do
      expect(@alocacoes.transform_values { |alocacao| alocacao.active?(date: Date.new(2026, 7, 15)) })
        .to eq("DESDE-JANEIRO" => true, "SO-EM-AGOSTO" => false)
    end
  end

  describe "o filtro \"Possui bolsa?\"" do
    let(:ativas) { { scholarship_durations_active: "1" } }
    let(:sem_bolsa) { { scholarship_durations_active: "0" } }

    # O id de um registro por matrícula, o que o bloco devolve para ela.
    def por_matricula
      @alocacoes.transform_values { |alocacao| yield(alocacao.enrollment).id }
    end

    shared_examples "\"Não\" para quem ainda não começou a bolsa" do
      it "traz em \"Não\" quem só tem bolsa futura", pending: "issue #848" do
        expect(filtradas(sem_bolsa, Date.new(2026, 7, 15))).to eq(["SO-EM-AGOSTO"])
      end
    end

    describe "das matrículas" do
      let(:caminho) { enrollments_path }
      let(:registros) { por_matricula(&:itself) }

      it_behaves_like "filtro que conta a bolsa a partir do início"
      it_behaves_like "\"Não\" para quem ainda não começou a bolsa"
    end

    describe "das inscrições em disciplinas" do
      let(:caminho) { class_enrollments_path }
      let!(:registros) { por_matricula { |matricula| FactoryBot.create(:class_enrollment, enrollment: matricula) } }

      it_behaves_like "filtro que conta a bolsa a partir do início"
      it_behaves_like "\"Não\" para quem ainda não começou a bolsa"
    end

    describe "dos pedidos de inscrição" do
      let(:caminho) { enrollment_requests_path }
      let!(:registros) { por_matricula { |matricula| FactoryBot.create(:enrollment_request, enrollment: matricula) } }

      it_behaves_like "filtro que conta a bolsa a partir do início"
      it_behaves_like "\"Não\" para quem ainda não começou a bolsa"
    end

    describe "das disciplinas dos pedidos de inscrição" do
      let(:caminho) { class_enrollment_requests_path }
      let!(:registros) do
        por_matricula do |matricula|
          FactoryBot.create(:class_enrollment_request, course_class: FactoryBot.create(:course_class),
            enrollment_request: FactoryBot.create(:enrollment_request, enrollment: matricula))
        end
      end

      it_behaves_like "filtro que conta a bolsa a partir do início"
      it_behaves_like "\"Não\" para quem ainda não começou a bolsa"
    end
  end
end
