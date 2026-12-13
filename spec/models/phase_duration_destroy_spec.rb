# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# A duracao de etapa de um nivel que ja tem prorrogacao ou conclusao daquela
# etapa nao deveria ser excluida: o prazo de quem ja a usa ficaria sem base. O
# before_destroy :validate_destroy acha o impedimento e devolve false, que
# deixou de interromper o callback no Rails 5 (o certo e throw(:abort)).
RSpec.describe PhaseDuration, "exclusao com a etapa em uso no nivel", type: :model do
  before(:each) do
    @phase = FactoryBot.create(:phase)
    @level = FactoryBot.create(:level)
    @duration = FactoryBot.create(:phase_duration, phase: @phase, level: @level)
    @enrollment = FactoryBot.create(:enrollment, level: @level)
  end

  def com_conclusao
    FactoryBot.create(:accomplishment, enrollment: @enrollment, phase: @phase)
  end

  def com_prorrogacao
    deferral_type = FactoryBot.create(:deferral_type, phase: @phase)
    FactoryBot.create(:deferral, enrollment: @enrollment, deferral_type: deferral_type)
  end

  # Controle: sem uso da etapa no nivel, a exclusao segue, antes e depois do
  # conserto.
  it "apaga quando nenhuma matricula do nivel usa a etapa" do
    @duration.destroy

    expect(PhaseDuration.exists?(@duration.id)).to be false
  end

  # Controles: a guarda ve o impedimento em cada cenario; o que falha e so a
  # interrupcao do callback.
  it "acha o impedimento da conclusao da etapa" do
    com_conclusao

    expect(@duration.send(:validate_destroy)).to be false
  end

  it "acha o impedimento da prorrogacao da etapa" do
    com_prorrogacao

    expect(@duration.send(:validate_destroy)).to be false
  end

  it "nao apaga quando uma matricula do nivel ja concluiu a etapa", pending: "issue #725" do
    com_conclusao

    @duration.destroy

    expect(PhaseDuration.exists?(@duration.id)).to be true
    expect(@duration.errors[:base]).to be_present
  end

  it "nao apaga quando uma matricula do nivel ja tem prorrogacao da etapa", pending: "issue #725" do
    com_prorrogacao

    @duration.destroy

    expect(PhaseDuration.exists?(@duration.id)).to be true
    expect(@duration.errors[:base]).to be_present
  end
end
