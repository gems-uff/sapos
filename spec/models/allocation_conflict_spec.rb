# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O choque de horario entre alocacoes da mesma turma, nos caminhos que o
# allocation_spec.rb nao percorre: ele so valida alocacao nova contra uma
# unica outra. O mutant mostrou que a edicao (a alocacao nao choca consigo
# mesma, mas choca com as outras), a turma com mais de uma alocacao no dia e
# o horario em branco podiam mudar sem que nenhum spec percebesse.
RSpec.describe Allocation, "choque de horário na turma", type: :model do
  before(:each) do
    @turma = FactoryBot.create(:course_class)
    @dia = I18n.translate("date.day_names").first
  end

  def alocar(inicio, fim)
    Allocation.create!(course_class: @turma, day: @dia, start_time: inicio, end_time: fim)
  end

  it "aceita editar uma alocação sem mexer no horário" do
    alocacao = alocar(10, 12)
    alocacao.reload.room = "Sala 1"

    expect(alocacao).to be_valid
  end

  it "recusa editar uma alocação para um horário que choca com outra da turma" do
    alocacao = alocar(10, 12)
    alocar(14, 16)
    alocacao.start_time = 15
    alocacao.end_time = 17

    expect(alocacao).to have_error(:scheduling_conflict).on :start_time
  end

  it "não acusa choque com a alocação de outra turma no mesmo horário" do
    Allocation.create!(course_class: FactoryBot.create(:course_class), day: @dia, start_time: 10, end_time: 12)
    nova = Allocation.new(course_class: @turma, day: @dia, start_time: 10, end_time: 12)

    expect(nova).to be_valid
  end

  it "acusa um choque só, mesmo quando a alocação choca com duas" do
    alocar(10, 12)
    alocar(12, 14)
    nova = Allocation.new(course_class: @turma, day: @dia, start_time: 11, end_time: 13)

    expect(nova).to have_error(:scheduling_conflict).on :start_time
    expect(nova.errors.details[:end_time]).to be_empty
  end

  it "acha o choque com a segunda alocação do dia quando a primeira não choca" do
    alocar(7, 9)
    alocar(14, 16)
    nova = Allocation.new(course_class: @turma, day: @dia, start_time: 15, end_time: 17)

    expect(nova).to have_error(:scheduling_conflict).on :start_time
  end

  it "com o início em branco, não procura choque (compararia nil com hora)" do
    alocar(10, 12)
    nova = Allocation.new(course_class: @turma, day: @dia, start_time: nil, end_time: 11)

    expect { nova.valid? }.not_to raise_error
    expect(nova.errors.details[:start_time]).to include(error: :blank)
    expect(nova.errors.details.values.flatten).not_to include(error: :scheduling_conflict)
  end

  it "com o fim em branco, não procura choque (compararia nil com hora)" do
    alocar(10, 12)
    nova = Allocation.new(course_class: @turma, day: @dia, start_time: 11, end_time: nil)

    expect { nova.valid? }.not_to raise_error
    expect(nova.errors.details[:end_time]).to include(error: :blank)
    expect(nova.errors.details.values.flatten).not_to include(error: :scheduling_conflict)
  end
end
