# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Suspensao ativa nao pode sobrepor outra suspensao ativa da mesma bolsa. O
# scholarship_suspension_spec.rb testa so datas identicas, que satisfazem os
# dois ramos da condicao de sobreposicao ao mesmo tempo, e suspensao
# existente inativa. O mutant mostrou que qualquer ramo, o filtro pela bolsa,
# a exclusao do proprio registro e a leitura do `active` da suspensao nova
# podiam sumir sem que nenhum spec percebesse.
RSpec.describe ScholarshipSuspension, "sobreposição de suspensões ativas", type: :model do
  before(:each) do
    @duracao = duracao_de_bolsa
    @marco_abril = suspender(@duracao, Date.new(2026, 3, 1), Date.new(2026, 4, 30))
  end

  def duracao_de_bolsa
    level = FactoryBot.create(:level)
    enrollment = FactoryBot.create(:enrollment, level: level)
    scholarship = FactoryBot.create(:scholarship, level: level,
      start_date: Date.new(2026, 1, 1), end_date: Date.new(2026, 12, 31))
    ScholarshipDuration.create!(scholarship: scholarship, enrollment: enrollment,
      start_date: Date.new(2026, 1, 1), end_date: Date.new(2026, 12, 31))
  end

  def suspender(duracao, inicio, fim, active: true)
    ScholarshipSuspension.create!(scholarship_duration: duracao, start_date: inicio, end_date: fim, active: active)
  end

  def nova(inicio, fim, duracao: @duracao, active: true)
    ScholarshipSuspension.new(scholarship_duration: duracao, start_date: inicio, end_date: fim, active: active)
  end

  it "aceita outra suspensão ativa da mesma bolsa que não sobrepõe" do
    expect(nova(Date.new(2026, 6, 1), Date.new(2026, 7, 31))).to be_valid
  end

  it "aceita a que termina antes de a existente começar" do
    expect(nova(Date.new(2026, 1, 1), Date.new(2026, 2, 28))).to be_valid
  end

  it "recusa a que começa antes e termina dentro da existente" do
    expect(nova(Date.new(2026, 2, 1), Date.new(2026, 3, 31))).to have_error(:active_suspension).on :base
  end

  it "recusa a que começa dentro da existente" do
    expect(nova(Date.new(2026, 4, 1), Date.new(2026, 5, 31))).to have_error(:active_suspension).on :base
  end

  it "aceita a sobreposição com a suspensão de outra bolsa" do
    expect(nova(Date.new(2026, 3, 1), Date.new(2026, 4, 30), duracao: duracao_de_bolsa)).to be_valid
  end

  it "aceita a suspensão inativa sobre a ativa" do
    expect(nova(Date.new(2026, 3, 1), Date.new(2026, 4, 30), active: false)).to be_valid
  end

  it "aceita editar a suspensão ativa existente, que não sobrepõe a si mesma" do
    @marco_abril.reload.end_date = Date.new(2026, 5, 31)

    expect(@marco_abril).to be_valid
  end
end
