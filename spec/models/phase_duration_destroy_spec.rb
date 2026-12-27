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

  # O uso da etapa fora do nivel, ou de outra etapa no nivel, nao e impedimento:
  # a exclusao segue e nao acusa nada, nem na duracao nem na etapa.
  def expect_exclusao_sem_impedimento
    @duration.destroy

    expect(@duration).to be_destroyed
    expect(@duration.errors[:base]).to be_empty
    expect(@phase.errors[:base]).to be_empty
  end

  it "nao acusa impedimento pela prorrogacao da etapa em outro nivel" do
    outra_duracao = FactoryBot.create(:phase_duration, phase: @phase)
    prorrogacao = FactoryBot.build(
      :deferral,
      enrollment: FactoryBot.create(:enrollment, level: outra_duracao.level),
      deferral_type: FactoryBot.create(:deferral_type, phase: @phase)
    )
    # A factory poe a matricula no primeiro nivel da etapa, que aqui e o @level.
    prorrogacao.enrollment.level = outra_duracao.level
    prorrogacao.save!

    expect_exclusao_sem_impedimento
  end

  it "nao acusa impedimento pelo tipo de prorrogacao que ninguem usou" do
    FactoryBot.create(:deferral_type, phase: @phase)

    expect_exclusao_sem_impedimento
  end

  it "nao acusa impedimento pela conclusao de outra etapa no nivel" do
    outra_etapa = FactoryBot.create(:phase_duration, level: @level).phase
    FactoryBot.create(:accomplishment, enrollment: @enrollment, phase: outra_etapa)
    expect(@enrollment.reload.level).to eq(@level)

    expect_exclusao_sem_impedimento
  end

  it "nao acusa impedimento pela matricula do nivel que nada concluiu" do
    expect(@enrollment.accomplishments).to be_empty

    expect_exclusao_sem_impedimento
  end

  # O banco carregado do schema nao tem chave estrangeira, e a linha pode
  # apontar para etapa ou nivel que ja nao existe.
  it "apaga a duracao que ficou sem a etapa" do
    @duration.update_columns(phase_id: nil)

    expect(PhaseDuration.find(@duration.id).destroy).to be_destroyed
  end

  it "apaga a duracao que ficou sem o nivel" do
    @duration.update_columns(level_id: nil)

    expect(PhaseDuration.find(@duration.id).destroy).to be_destroyed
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
