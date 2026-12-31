# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261230210100_remove_candidate_can_see_flags.rb")

# As marcas que mostravam ao candidato pareceres, consolidação e posição saem do
# sistema (#855). A migration apaga as colunas só quando nenhuma está ligada;
# com uso, para antes de mudar o banco.
RSpec.describe RemoveCandidateCanSeeFlags do
  before(:each) do
    scratch_admission_processes
    described_class::FLAGS.each do |table, flags|
      scratch_connection.create_table(table) do |t|
        t.string :name
        flags.each { |flag| t.boolean flag, default: false, null: false }
      end
    end
    scratch_insert(:admission_phases, id: 1, name: "Fase")
    scratch_insert(:ranking_configs, id: 1, name: "Ranking")
  end

  def columns_left
    described_class::FLAGS.keys.map { |table| scratch_columns(table) }
  end

  it "tira as quatro colunas quando nenhuma marca está ligada" do
    run_migration(described_class, :up)

    expect(columns_left).to eq([%w[id name], %w[id name]])
    expect([scratch_count(:admission_phases), scratch_count(:ranking_configs)]).to eq([1, 1])
  end

  described_class::FLAGS.each do |table, flags|
    flags.each do |flag|
      it "para sem mudar nada com #{table}.#{flag} ligada" do
        scratch_insert(table, id: 7, name: "Ligada", flag => true)
        before = columns_left

        expect { run_migration(described_class, :up) }.to raise_error(/: 1 \(id 7\); em edital em andamento: 0\.$.*issues\/855/m)
        expect(columns_left).to eq(before)
        expect(scratch_count(table)).to eq(2)
      end
    end
  end

  it "repõe as colunas desligadas na volta" do
    before = columns_left
    run_migration(described_class, :up)
    run_migration(described_class, :down)

    expect(columns_left).to eq(before)
    expect(scratch_connection.select_value("SELECT candidate_can_see FROM ranking_configs").to_i).to eq(0)
  end
end
