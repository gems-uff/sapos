# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

RSpec.describe ScholarshipTypeValue, type: :model do
  it { should be_able_to_be_destroyed }
  it { should belong_to(:scholarship_type) }
  it { should belong_to(:level) }

  subject { FactoryBot.build :scholarship_type_value }

  context "Validacao" do
    it { should be_valid }
    it { should validate_presence_of(:value) }
    it { should validate_presence_of(:start_date) }
    it { should validate_numericality_of(:value).is_greater_than_or_equal_to(0) }

    context "Periodos que se cruzam" do
      let(:type) { FactoryBot.create :scholarship_type }
      let(:level) { FactoryBot.create :level }
      before(:each) do
        FactoryBot.create :scholarship_type_value, scholarship_type: type, level: level,
          start_date: Date.new(2015, 1, 1), end_date: Date.new(2020, 1, 1)
      end

      it "recusa periodo que cruza outro do mesmo tipo e nivel" do
        other = FactoryBot.build :scholarship_type_value, scholarship_type: type, level: level,
          start_date: Date.new(2018, 1, 1), end_date: nil
        expect(other).to have_error(:overlapping_period).on(:base)
      end

      it "aceita periodo que comeca no dia em que o anterior termina" do
        other = FactoryBot.build :scholarship_type_value, scholarship_type: type, level: level,
          start_date: Date.new(2020, 1, 1), end_date: nil
        expect(other).to be_valid
      end

      it "aceita periodo que cruza outro de nivel diferente" do
        other = FactoryBot.build :scholarship_type_value, scholarship_type: type,
          start_date: Date.new(2018, 1, 1), end_date: nil
        expect(other).to be_valid
      end

      it "aceita periodo que cruza outro de tipo de bolsa diferente" do
        other = FactoryBot.build :scholarship_type_value, level: level,
          start_date: Date.new(2018, 1, 1), end_date: nil
        expect(other).to be_valid
      end
    end
  end

  context "to_label" do
    it "mostra nível, valor e data de início" do
      level = FactoryBot.create(:level)
      valor = FactoryBot.build(:scholarship_type_value, level: level, start_date: Date.new(2026, 12, 1))
      expect(valor.to_label).to eq("#{level.to_label} #{I18n.l(Date.new(2026, 12, 1))}")
    end

    it "devolve texto vazio para registro vazio" do
      expect(ScholarshipTypeValue.new.to_label).to eq("")
    end
  end

  context "Valor vigente em uma data" do
    let(:type) { FactoryBot.create :scholarship_type }
    let(:level) { FactoryBot.create :level }
    let!(:old) do
      FactoryBot.create :scholarship_type_value, scholarship_type: type, level: level,
        value: 1000, start_date: Date.new(2020, 1, 1), end_date: Date.new(2023, 1, 1)
    end
    let!(:current) do
      FactoryBot.create :scholarship_type_value, scholarship_type: type, level: level,
        value: 1500, start_date: Date.new(2023, 1, 1), end_date: nil
    end

    it { expect(ScholarshipTypeValue.on_date(Date.new(2022, 12, 31))).to contain_exactly(old) }
    it { expect(ScholarshipTypeValue.on_date(Date.new(2023, 1, 1))).to contain_exactly(current) }
    it { expect(ScholarshipTypeValue.on_date(Date.new(2019, 12, 31))).to be_empty }
  end
end
