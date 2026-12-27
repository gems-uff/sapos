# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# Gravar a duracao de uma etapa num nivel refaz o prazo (PhaseCompletion) das
# matriculas daquele nivel naquela etapa, e so o delas.
RSpec.describe PhaseDuration, "prazos das matriculas ao mudar a duracao", type: :model do
  before(:each) do
    # A outra etapa e o outro nivel nascem primeiro para que a duracao nao
    # tenha, num banco vazio, o mesmo id da etapa e do nivel dela.
    @outra_etapa = FactoryBot.create(:phase)
    @outro_nivel = FactoryBot.create(:level)
    @etapa = FactoryBot.create(:phase)
    @nivel = FactoryBot.create(:level)
    @duracao = criar_duracao(@etapa, @nivel)
    criar_duracao(@etapa, @outro_nivel)
    criar_duracao(@outra_etapa, @nivel)
    @matricula = criar_matricula(@nivel)
    @matricula_do_outro_nivel = criar_matricula(@outro_nivel)
  end

  def criar_duracao(etapa, nivel)
    FactoryBot.create(:phase_duration, phase: etapa, level: nivel,
      deadline_semesters: 0, deadline_months: 6, deadline_days: 0)
  end

  def criar_matricula(nivel)
    FactoryBot.create(:enrollment, level: nivel, admission_date: Date.new(2023, 1, 1))
  end

  def prazos(matricula, etapa)
    PhaseCompletion.where(enrollment_id: matricula.id, phase_id: etapa.id)
  end

  def mudar_para_doze_meses
    PhaseDuration.find(@duracao.id).update!(deadline_months: 12)
  end

  # O PhaseCompletion refaz o prazo ao ser carregado (after_initialize), e o
  # registro lido traria o prazo certo mesmo com o banco velho. As consultas
  # leem a coluna, e e ela que se confere aqui.
  it "grava o prazo novo da matricula do nivel" do
    antes = prazos(@matricula, @etapa).pluck(:due_date).sole

    mudar_para_doze_meses

    depois = prazos(@matricula, @etapa).pluck(:due_date).sole
    expect(depois.to_date).to eq(antes.to_date + 6.months)
  end

  it "nao mexe no prazo da mesma etapa em outro nivel" do
    prazo = prazos(@matricula_do_outro_nivel, @etapa).sole

    mudar_para_doze_meses

    expect(prazos(@matricula_do_outro_nivel, @etapa).sole).to eq(prazo)
  end

  it "nao mexe no prazo de outra etapa no mesmo nivel" do
    prazo = prazos(@matricula, @outra_etapa).sole

    mudar_para_doze_meses

    expect(prazos(@matricula, @outra_etapa).sole).to eq(prazo)
  end
end
