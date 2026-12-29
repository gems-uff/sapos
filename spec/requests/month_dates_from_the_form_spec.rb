# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# As telas pedem mês e ano e mandam o dia 1. O desligamento é gravado no último
# dia do mês e a admissão, no dia 1; reabrir o formulário e gravar sem trocar o
# mês não altera o registro nem cria versão no histórico.
RSpec.describe "Datas de mês e ano gravadas pelas telas", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-datas@ic.uff.br", "Adm")
    @matricula = FactoryBot.create(:enrollment, admission_date: Date.new(2024, 3, 1))
    @motivo = FactoryBot.create(:dismissal_reason)
  end

  def mes_e_ano(coluna, ano, mes)
    { "#{coluna}(1i)" => ano.to_s, "#{coluna}(2i)" => mes.to_s, "#{coluna}(3i)" => "1" }
  end

  # O valor escolhido em cada select do formulário que está na página.
  def escolhido(nome)
    Nokogiri::HTML(response.body).at_css("[name='record[#{nome}]']").then do |campo|
      campo.name == "select" ? campo.at_css("option[selected]")&.[]("value") : campo["value"]
    end
  end

  describe "o desligamento" do
    def campos(ano, mes)
      { enrollment: @matricula.id.to_s, dismissal_reason: @motivo.id.to_s, obs: "", **mes_e_ano("date", ano, mes) }
    end

    it "é gravado no último dia do mês" do
      post dismissals_path, params: { record: campos(2026, 4) }
      expect(@matricula.reload.dismissal&.date).to eq(Date.new(2026, 4, 30))
    end

    it "volta ao formulário com o mês e o ano gravados e o dia 1" do
      desligamento = FactoryBot.create(:dismissal, enrollment: @matricula, date: Date.new(2026, 3, 31), obs: nil)
      get edit_dismissal_path(desligamento)
      expect(%w[date(1i) date(2i) date(3i)].map { |nome| escolhido(nome) }).to eq(%w[2026 3 1])
    end

    it "reenviado sem trocar o mês continua igual e não cria versão" do
      desligamento = FactoryBot.create(:dismissal, enrollment: @matricula, dismissal_reason: @motivo,
        date: Date.new(2026, 4, 30), obs: nil)
      expect { patch dismissal_path(desligamento), params: { record: campos(2026, 4) } }
        .not_to change { desligamento.versions.count }
      expect(desligamento.reload.date).to eq(Date.new(2026, 4, 30))
    end

    it "passa ao último dia do outro mês quando o mês é trocado" do
      desligamento = FactoryBot.create(:dismissal, enrollment: @matricula, dismissal_reason: @motivo,
        date: Date.new(2026, 4, 30), obs: nil)
      expect { patch dismissal_path(desligamento), params: { record: campos(2026, 2) } }
        .to change { desligamento.versions.count }.by(1)
      expect(desligamento.reload.date).to eq(Date.new(2026, 2, 28))
    end
  end

  describe "a admissão" do
    def campos(ano, mes)
      {
        enrollment_number: @matricula.enrollment_number, student: @matricula.student_id.to_s,
        level: @matricula.level_id.to_s, enrollment_status: @matricula.enrollment_status_id.to_s,
        **mes_e_ano("admission_date", ano, mes)
      }
    end

    it "reenviada sem trocar o mês continua igual e não cria versão (controle)" do
      expect { patch enrollment_path(@matricula), params: { record: campos(2024, 3) } }
        .not_to change { @matricula.versions.count }
      expect(@matricula.reload.admission_date).to eq(Date.new(2024, 3, 1))
    end

    it "vai ao dia 1 do outro mês quando o mês é trocado (controle)" do
      expect { patch enrollment_path(@matricula), params: { record: campos(2024, 4) } }
        .to change { @matricula.versions.count }.by(1)
      expect(@matricula.reload.admission_date).to eq(Date.new(2024, 4, 1))
    end
  end

  # Sem data de defesa, a filiação de cada membro da banca é a que valia no
  # desligamento, isto é, no último dia do mês dele.
  describe "a filiação da banca sem data de defesa" do
    before(:each) do
      membro = FactoryBot.create(:professor, name: "Membro da Banca")
      filiar(membro, "Instituição Anterior", Date.new(2010, 1, 1), Date.new(2026, 4, 15))
      filiar(membro, "Instituição de Abril", Date.new(2026, 4, 15), Date.new(2026, 5, 1))
      filiar(membro, "Instituição de Maio", Date.new(2026, 5, 1), nil)
      FactoryBot.create(:thesis_defense_committee_participation, enrollment: @matricula, professor: membro)
      FactoryBot.create(:dismissal, enrollment: @matricula, date: Date.new(2026, 4, 1))
    end

    def filiar(professor, nome, inicio, fim)
      FactoryBot.create(:affiliation, professor: professor, start_date: inicio, end_date: fim,
        institution: FactoryBot.create(:institution, name: nome))
    end

    it "no detalhe da matrícula" do
      get enrollment_path(@matricula)
      expect(response.body.scan(/Instituição (?:Anterior|de Abril|de Maio)/)).to eq(["Instituição de Abril"])
    end

    it "no histórico em PDF" do
      get academic_transcript_pdf_enrollment_path(@matricula, format: :pdf)
      expect(pdf_representation(response.body)).to include("Membro da Banca / Instituição de Abril")
    end

    it "é a do dia da defesa, quando há data (controle)" do
      @matricula.update!(thesis_defense_date: Date.new(2026, 4, 10))
      get enrollment_path(@matricula)
      expect(response.body.scan(/Instituição (?:Anterior|de Abril|de Maio)/)).to eq(["Instituição Anterior"])
    end
  end
end
