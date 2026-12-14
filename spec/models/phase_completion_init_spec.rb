# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O PhaseCompletion calcula prazo e conclusao ao ser instanciado
# (after_initialize :init). O mutant mostrou que a guarda de entrada podia
# sumir -- e e ela que deixa instanciar o registro vazio, como o formulario de
# inclusao do active_scaffold faz -- e que a conclusao calculada na
# instanciacao nao era conferida por spec nenhum.
RSpec.describe PhaseCompletion, "cálculo ao instanciar", type: :model do
  it "instancia sem matrícula e sem etapa, como o formulário de inclusão" do
    expect { PhaseCompletion.new }.not_to raise_error
  end

  it "instancia com a matrícula e sem a etapa" do
    expect { PhaseCompletion.new(enrollment: FactoryBot.build(:enrollment)) }.not_to raise_error
  end

  it "instancia com a etapa, que tem prazo, e sem a matrícula" do
    etapa = FactoryBot.create(:phase)
    FactoryBot.create(:phase_duration, phase: etapa)

    expect { PhaseCompletion.new(phase: etapa.reload) }.not_to raise_error
  end

  it "traz a conclusão da realização da etapa na matrícula" do
    allow(Notifier).to receive(:send_emails)
    level = FactoryBot.create(:level)
    etapa = FactoryBot.create(:phase)
    FactoryBot.create(:phase_duration, phase: etapa, level: level,
      deadline_semesters: 0, deadline_months: 6, deadline_days: 0)
    etapa.reload
    matricula = FactoryBot.create(:enrollment, level: level, admission_date: Date.new(2023, 1, 1))
    FactoryBot.create(:accomplishment, enrollment: matricula, phase: etapa, conclusion_date: Date.new(2023, 5, 10))

    expect(PhaseCompletion.new(enrollment: matricula, phase: etapa).completion_date.to_date)
      .to eq(Date.new(2023, 5, 10))
  end
end
