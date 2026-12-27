# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Datas de mês e ano valem pelo mês inteiro: a bolsa está ativa do dia 1 do mês
# de início ao último dia do mês do seu fim, que é o encerramento, se houver, ou
# a data limite. As duas validações de sobreposição
# (scholarship_duration_overlap_spec.rb), a busca por bolsa disponível e os
# filtros de bolsa ativa já tratam assim; ScholarshipDuration#active? para no mês
# anterior ao encerramento, e com ele a marca de bolsista na lista da turma.
#
# O desligamento só é recusado quando a bolsa vai além do mês dele. O controle
# do mês do encerramento protege o que já é aceito: a validação consulta
# active? no dia 1 do mês, e corrigir só active? passaria a recusá-lo.
RSpec.describe "Mês do fim da bolsa", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  before(:each) { travel_to Time.zone.local(2026, 5, 15, 12) }
  after(:each) { travel_back }

  # Alocação de +inicio+ a junho de 2026, encerrada em +encerramento+.
  def alocar(inicio: Date.new(2026, 1, 1), encerramento: nil)
    nivel = FactoryBot.create(:level)
    @bolsa = FactoryBot.create(:scholarship, level: nivel,
      start_date: Date.new(2026, 1, 1), end_date: Date.new(2027, 12, 31))
    @matricula = FactoryBot.create(:enrollment, level: nivel, admission_date: Date.new(2026, 1, 1),
      student: FactoryBot.create(:student, name: "Aluna Bolsista"))
    @alocacao = FactoryBot.create(:scholarship_duration, scholarship: @bolsa, enrollment: @matricula,
      start_date: inicio, end_date: Date.new(2026, 6, 1), cancel_date: encerramento)
  end

  def entrar
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-encerramento@ic.uff.br", "Adm")
  end

  describe "a alocação encerrada em maio" do
    before(:each) { alocar(encerramento: Date.new(2026, 5, 1)) }

    it "está ativa até abril e deixa de estar em junho (controle)" do
      expect(@alocacao.active?(date: Date.new(2026, 4, 30))).to be(true)
      expect(@alocacao.active?(date: Date.new(2026, 6, 1))).to be(false)
    end

    it "ocupa a bolsa em maio, na busca por bolsa disponível (controle)" do
      disponiveis = lambda do |mes|
        valor = { use: "yes", month: mes.to_s, year: "2026" }
        Scholarship.where(*ScholarshipsController.condition_for_available_column(nil, valor, nil))
      end
      expect(disponiveis.call(5)).not_to include(@bolsa)
      expect(disponiveis.call(6)).to include(@bolsa)
    end

    it "sai em maio no filtro de alocações ativas (controle)" do
      condicao = ScholarshipDurationsController.condition_for_active_column(nil, "active", nil)
      expect(ScholarshipDuration.where(*condicao)).to eq([@alocacao])
    end

    [1, 15, 31].each do |dia|
      it "está ativa em #{dia} de maio", pending: "issue #831" do
        expect(@alocacao.active?(date: Date.new(2026, 5, dia))).to be(true)
      end
    end
  end

  describe "a alocação encerrada no próprio mês do fim" do
    before(:each) { alocar(encerramento: Date.new(2026, 6, 1)) }

    it "está ativa no último mês", pending: "issue #831" do
      expect(@alocacao.active?(date: Date.new(2026, 6, 15))).to be(true)
    end
  end

  describe "a lista da turma, impressa em maio" do
    def resumo_da_turma
      turma = FactoryBot.create(:course_class)
      FactoryBot.create(:class_enrollment, course_class: turma, enrollment: @matricula)
      entrar
      get summary_pdf_course_class_path(turma, format: :pdf)
      expect(response).to have_http_status(:ok)
      pdf_representation(response.body)
    end

    it "marca com asterisco o aluno da alocação sem encerramento (controle)" do
      alocar
      expect(resumo_da_turma.include?("Aluna Bolsista *")).to be(true)
    end

    it "não marca o aluno da alocação encerrada em abril (controle)" do
      alocar(encerramento: Date.new(2026, 4, 1))
      texto = resumo_da_turma
      expect(texto.include?("Aluna Bolsista")).to be(true)
      expect(texto.include?("Aluna Bolsista *")).to be(false)
    end

    it "marca o aluno da alocação encerrada em maio", pending: "issue #831" do
      alocar(encerramento: Date.new(2026, 5, 1))
      expect(resumo_da_turma.include?("Aluna Bolsista *")).to be(true)
    end
  end

  describe "o desligamento, pela tela" do
    # A tela manda mês e ano, e o desligamento é gravado no dia 1. Devolve o
    # desfecho, para que a falha diga qual foi sem imprimir a página.
    def desligar(mes)
      entrar
      post dismissals_path, params: { record: {
        enrollment: @matricula.id.to_s, dismissal_reason: FactoryBot.create(:dismissal_reason).id.to_s,
        "date(1i)" => "2026", "date(2i)" => mes.to_s, "date(3i)" => "1", obs: ""
      } }
      return :aceito if Dismissal.exists?(enrollment_id: @matricula.id, date: Date.new(2026, mes, 1))
      recusa = I18n.t("activerecord.errors.models.dismissal.enrollment_has_scholarship")
      response.body.include?(recusa) ? :recusado_pela_bolsa : :outro_desfecho
    end

    it "é aceito no mês em que a bolsa termina no prazo, sem encerramento",
      pending: "issue #831" do
      alocar
      expect(desligar(6)).to eq(:aceito)
    end

    it "é aceito no mês do encerramento antecipado (controle)" do
      alocar(encerramento: Date.new(2026, 5, 1))
      expect(desligar(5)).to eq(:aceito)
    end

    it "é aceito no mês do encerramento que coincide com a data limite (controle)" do
      alocar(encerramento: Date.new(2026, 6, 1))
      expect(desligar(6)).to eq(:aceito)
    end

    it "é recusado antes do mês da data limite, sem encerramento (controle)" do
      alocar
      expect(desligar(5)).to eq(:recusado_pela_bolsa)
    end

    it "é recusado antes do mês do encerramento (controle)" do
      alocar(encerramento: Date.new(2026, 5, 1))
      expect(desligar(4)).to eq(:recusado_pela_bolsa)
    end

    it "é aceito depois da data limite, sem encerramento (controle)" do
      alocar
      expect(desligar(7)).to eq(:aceito)
    end

    it "é aceito depois do encerramento, antes da data limite (controle)" do
      alocar(encerramento: Date.new(2026, 4, 1))
      expect(desligar(5)).to eq(:aceito)
    end

    it "é aceito antes de a bolsa começar (controle)" do
      alocar(inicio: Date.new(2026, 3, 1))
      expect(desligar(2)).to eq(:aceito)
    end
  end
end
