# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A suspensao conta meses inteiros: o fim gravado e o ultimo dia do mes
# (before_save :update_end_date). O mutant mostrou que o ajuste podia sumir
# sem que nenhum spec percebesse.
RSpec.describe ScholarshipSuspension, "fim gravado no último dia do mês", type: :model do
  it "grava o fim no último dia do mês informado" do
    level = FactoryBot.create(:level)
    scholarship = FactoryBot.create(:scholarship, level: level,
      start_date: Date.new(2026, 1, 1), end_date: Date.new(2026, 12, 31))
    duracao = ScholarshipDuration.create!(scholarship: scholarship,
      enrollment: FactoryBot.create(:enrollment, level: level),
      start_date: Date.new(2026, 1, 1), end_date: Date.new(2026, 12, 31))

    suspensao = ScholarshipSuspension.create!(scholarship_duration: duracao, active: true,
      start_date: Date.new(2026, 3, 1), end_date: Date.new(2026, 4, 15))

    expect(ScholarshipSuspension.where(id: suspensao.id).pick(:end_date).to_date).to eq(Date.new(2026, 4, 30))
  end
end
