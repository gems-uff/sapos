# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Gravar uma prorrogacao estende o prazo da etapa dela naquela matricula
# (Deferral#recalculate_due_date_for_phase_completion, num after_commit). O
# calculo do prazo com prorrogacao tem spec (Phase#total_duration), o recalculo
# disparado pela prorrogacao nao tinha: o mutant mostrou que o efeito inteiro
# podia sumir, ou cair na etapa ou na matricula erradas, sem que nada falhasse.
RSpec.describe Deferral, "prazo da etapa ao gravar", type: :model do
  before(:each) do
    @level = FactoryBot.create(:level)
    # Criadas antes das que interessam, para que a busca sem o filtro certo
    # (`.first` so pela matricula ou so pela etapa) caia nelas.
    @outra_etapa = etapa_com_prazo(meses: 3)
    @etapa = etapa_com_prazo(meses: 6)
    @outra_matricula = FactoryBot.create(:enrollment, level: @level, admission_date: admissao)
    @matricula = FactoryBot.create(:enrollment, level: @level, admission_date: admissao)
    @tipo = FactoryBot.create(:deferral_type, phase: @etapa,
      duration_semesters: 0, duration_months: 2, duration_days: 0)
  end

  def admissao
    Date.new(2023, 1, 1)
  end

  def etapa_com_prazo(meses:)
    etapa = FactoryBot.create(:phase)
    FactoryBot.create(:phase_duration, phase: etapa, level: @level,
      deadline_semesters: 0, deadline_months: meses, deadline_days: 0)
    etapa.reload
  end

  # O gravado na coluna, que as consultas SQL (relatorios, notificacoes) leem.
  # Carregar o registro nao serve: o after_initialize do PhaseCompletion
  # recalcula o prazo na memoria e esconderia o que esta no banco.
  def prazo(matricula, etapa)
    PhaseCompletion.where(enrollment: matricula, phase: etapa).pick(:due_date).to_date
  end

  it "estende o prazo da etapa da prorrogação, na matrícula dela" do
    expect(prazo(@matricula, @etapa)).to eq(DateUtils.add_to_date(admissao, 0, 6, 0))

    Deferral.create!(enrollment: @matricula, deferral_type: @tipo, approval_date: admissao + 1.month)

    expect(prazo(@matricula, @etapa)).to eq(DateUtils.add_to_date(admissao, 0, 8, 0))
  end

  it "não mexe no prazo de outra etapa nem no de outra matrícula" do
    Deferral.create!(enrollment: @matricula, deferral_type: @tipo, approval_date: admissao + 1.month)

    expect(prazo(@matricula, @outra_etapa)).to eq(DateUtils.add_to_date(admissao, 0, 3, 0))
    expect(prazo(@outra_matricula, @etapa)).to eq(DateUtils.add_to_date(admissao, 0, 6, 0))
  end
end
