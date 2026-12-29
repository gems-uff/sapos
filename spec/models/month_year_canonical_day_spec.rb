# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Datas de mês e ano valem pelo mês inteiro: a de início é gravada no dia 1 e a
# de fim, no último dia do mês. O formulário manda sempre o dia 1; quem garante
# a ponta certa é o modelo, já na atribuição, para que as validações que leem a
# data na memória (a do trancamento, por exemplo) vejam o valor que vai para o
# banco.
RSpec.describe "Dia gravado nas datas de mês e ano", type: :model do
  # O que a tela manda ao gravar: mês e ano escolhidos e o dia 1.
  def do_formulario(coluna, ano, mes)
    { "#{coluna}(1i)" => ano.to_s, "#{coluna}(2i)" => mes.to_s, "#{coluna}(3i)" => "1" }
  end

  describe "a data do desligamento" do
    before(:each) do
      @matricula = FactoryBot.create(:enrollment, admission_date: Date.new(2020, 3, 1))
      @desligamento = FactoryBot.build(:dismissal, enrollment: @matricula)
    end

    {
      "o dia 1" => [Date.new(2026, 4, 1), Date.new(2026, 4, 30)],
      "o meio do mês" => [Date.new(2026, 4, 13), Date.new(2026, 4, 30)],
      "fevereiro de ano comum" => [Date.new(2026, 2, 1), Date.new(2026, 2, 28)],
      "fevereiro de ano bissexto" => [Date.new(2024, 2, 1), Date.new(2024, 2, 29)],
      "dezembro" => [Date.new(2025, 12, 1), Date.new(2025, 12, 31)],
    }.each do |caso, (atribuida, esperada)|
      it "vai ao último dia do mês: #{caso}" do
        @desligamento.date = atribuida
        expect(@desligamento).to be_valid
        expect(@desligamento.date).to eq(esperada)
        @desligamento.save!
        expect(@desligamento.reload.date).to eq(esperada)
      end
    end

    it "fica no último dia do mês quando já está nele (controle)" do
      @desligamento.update!(date: Date.new(2026, 4, 30))
      expect(@desligamento.reload.date).to eq(Date.new(2026, 4, 30))
    end

    it "vai ao último dia do mês quando vem do formulário" do
      @desligamento.update!(do_formulario("date", 2026, 4))
      expect(@desligamento.reload.date).to eq(Date.new(2026, 4, 30))
    end

    it "em branco continua em branco e é recusada (controle)" do
      [nil, ""].each do |vazio|
        @desligamento.date = vazio
        expect(@desligamento).to have_error(:blank).on(:date)
        expect(@desligamento.date).to be_nil
      end
    end

    it "sem mês nem ano no formulário fica em branco (controle)" do
      @desligamento.date = Date.new(2026, 4, 1)
      @desligamento.send(:assign_multiparameter_attributes, [["date(3i)", "1"], ["date(2i)", ""], ["date(1i)", ""]])
      expect(@desligamento).to have_error(:blank).on(:date)
      expect(@desligamento.date).to be_nil
    end

    it "reenviada sem trocar o mês não altera o registro nem cria versão" do
      @desligamento.update!(date: Date.new(2026, 4, 30))
      desligamento = Dismissal.find(@desligamento.id)
      desligamento.assign_attributes(do_formulario("date", 2026, 4))
      expect(desligamento).not_to be_changed
      expect { desligamento.save! }.not_to change { desligamento.versions.count }
    end

    it "de outro mês altera o registro e cria versão (controle)" do
      @desligamento.update!(date: Date.new(2026, 4, 30))
      desligamento = Dismissal.find(@desligamento.id)
      desligamento.assign_attributes(do_formulario("date", 2026, 5))
      expect(desligamento).to be_changed
      expect { desligamento.save! }.to change { desligamento.versions.count }.by(1)
    end

    it "é aceita no mês da admissão e recusada no mês anterior (controle)" do
      @desligamento.date = Date.new(2020, 3, 1)
      expect(@desligamento).to be_valid
      @desligamento.date = Date.new(2020, 2, 29)
      expect(@desligamento).to have_error(:date_before_enrollment_admission_date).on(:date)
    end
  end

  describe "a data de admissão" do
    before(:each) { @matricula = FactoryBot.build(:enrollment) }

    {
      "o meio do mês" => [Date.new(2020, 3, 15), Date.new(2020, 3, 1)],
      "o último dia do mês" => [Date.new(2020, 2, 29), Date.new(2020, 2, 1)],
      "dezembro" => [Date.new(2020, 12, 31), Date.new(2020, 12, 1)],
    }.each do |caso, (atribuida, esperada)|
      it "vai ao dia 1 do mês: #{caso}" do
        @matricula.admission_date = atribuida
        expect(@matricula).to be_valid
        expect(@matricula.admission_date).to eq(esperada)
        @matricula.save!
        expect(@matricula.reload.admission_date).to eq(esperada)
      end
    end

    it "fica no dia 1 quando vem do formulário (controle)" do
      @matricula.update!(do_formulario("admission_date", 2020, 3))
      expect(@matricula.reload.admission_date).to eq(Date.new(2020, 3, 1))
    end

    it "em branco continua em branco e é recusada (controle)" do
      @matricula.admission_date = nil
      expect(@matricula).to have_error(:blank).on(:admission_date)
      expect(@matricula.admission_date).to be_nil
    end

    it "reenviada sem trocar o mês não altera o registro nem cria versão (controle)" do
      @matricula.update!(admission_date: Date.new(2020, 3, 1))
      matricula = Enrollment.find(@matricula.id)
      matricula.assign_attributes(do_formulario("admission_date", 2020, 3))
      expect(matricula).not_to be_changed
      expect { matricula.save! }.not_to change { matricula.versions.count }
    end

    it "de outro mês altera o registro e cria versão (controle)" do
      @matricula.update!(admission_date: Date.new(2020, 3, 1))
      matricula = Enrollment.find(@matricula.id)
      matricula.assign_attributes(do_formulario("admission_date", 2020, 4))
      expect { matricula.save! }.to change { matricula.versions.count }.by(1)
    end
  end

  # O formulário da matrícula grava desligamento e trancamento no mesmo envio, e
  # a matrícula valida os trancamentos antes do desligamento.
  describe "o desligamento e o trancamento novos no mesmo salvamento da matrícula" do
    before(:each) do
      @matricula = FactoryBot.create(:enrollment, admission_date: Date.new(2024, 3, 1))
      # O primeiro semestre vai de março a julho.
      @matricula.enrollment_holds.build(year: 2026, semester: 1, number_of_semesters: 1)
    end

    def desligar_em(data)
      @matricula.association(:dismissal).target =
        Dismissal.new(enrollment: @matricula, dismissal_reason: FactoryBot.create(:dismissal_reason), date: data)
    end

    it "são aceitos quando o trancamento termina no mês do desligamento" do
      desligar_em(Date.new(2026, 7, 1))
      expect(@matricula.valid?).to be(true), @matricula.enrollment_holds.first.errors.full_messages.inspect
    end

    it "são recusados quando o trancamento termina no mês seguinte ao do desligamento (controle)" do
      desligar_em(Date.new(2026, 6, 1))
      expect(@matricula).to have_error(:invalid).on(:enrollment_holds)
    end
  end
end
