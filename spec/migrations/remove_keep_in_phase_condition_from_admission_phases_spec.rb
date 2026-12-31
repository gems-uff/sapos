# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261230210000_remove_keep_in_phase_condition_from_admission_phases.rb")

# A segunda regra da fase sai do sistema (#855). A migration apaga a coluna só
# quando nenhuma fase a usa; com uso, para antes de mudar o banco.
RSpec.describe RemoveKeepInPhaseConditionFromAdmissionPhases do
  before(:each) do
    scratch_admission_processes
    scratch_connection.create_table(:form_conditions) do |t|
      t.string :mode
      t.integer :parent_id
    end
    %i[admission_committees admission_report_configs ranking_configs ranking_machines].each do |table|
      scratch_connection.create_table(table) { |t| t.integer :form_condition_id }
    end
    scratch_connection.create_table(:admission_phases) do |t|
      t.string :name
      t.integer :approval_condition_id
      t.integer :keep_in_phase_condition_id
      t.index :keep_in_phase_condition_id
    end
    scratch_insert(:form_conditions, id: 1, mode: "Condição")
    scratch_insert(:form_conditions, id: 2, mode: "Nenhuma")
    scratch_insert(:admission_phases, id: 10, name: "Sem regra", keep_in_phase_condition_id: nil)
  end

  it "tira a coluna quando nenhuma fase tem a regra" do
    run_migration(described_class, :up)

    expect(scratch_columns(:admission_phases)).to eq(%w[id name approval_condition_id])
    expect(scratch_count(:admission_phases)).to eq(1)
  end

  it "não conta como uso a condição de modo Nenhuma nem a que já foi apagada" do
    scratch_insert(:admission_phases, id: 11, name: "Nenhuma", keep_in_phase_condition_id: 2)
    scratch_insert(:admission_phases, id: 12, name: "Apagada", keep_in_phase_condition_id: 99)

    run_migration(described_class, :up)

    expect(scratch_columns(:admission_phases)).to eq(%w[id name approval_condition_id])
  end

  it "apaga a condição Nenhuma que só a regra apontava, com as de dentro, e nenhuma outra" do
    scratch_insert(:form_conditions, id: 3, mode: "Condição", parent_id: 2)
    scratch_insert(:form_conditions, id: 4, mode: "Condição", parent_id: 3)
    scratch_insert(:form_conditions, id: 5, mode: "Nenhuma", parent_id: 1)
    scratch_insert(:admission_phases, id: 11, name: "Nenhuma", keep_in_phase_condition_id: 2)
    scratch_insert(:admission_phases, id: 12, name: "Condição de dentro de outra", keep_in_phase_condition_id: 5)
    references = described_class::REFERENCES.each_with_index.map do |(table, column), index|
      scratch_insert(:form_conditions, id: 20 + index, mode: "Nenhuma")
      scratch_insert(:admission_phases, id: 20 + index, keep_in_phase_condition_id: 20 + index)
      scratch_insert(table, id: 40, column => 20 + index)
      20 + index
    end

    run_migration(described_class, :up)

    expect(scratch_connection.select_values("SELECT id FROM form_conditions ORDER BY id")).to eq([1, 5, *references])
  end

  it "para sem mudar nada quando há fase com a regra, dizendo quais" do
    scratch_insert(:admission_phases, id: 13, name: "Com regra", keep_in_phase_condition_id: 1)
    scratch_insert(:admission_phases, id: 14, name: "Outra", keep_in_phase_condition_id: 1)

    expect { run_migration(described_class, :up) }
      .to raise_error(/Fases que a têm: 2 \(id 13, 14\); em edital em andamento: 0\..*issues\/855/m)
    expect(scratch_columns(:admission_phases)).to include("keep_in_phase_condition_id")
    expect(scratch_count(:admission_phases)).to eq(3)
  end

  it "repõe a coluna vazia na volta" do
    run_migration(described_class, :up)
    run_migration(described_class, :down)

    expect(scratch_columns(:admission_phases)).to eq(%w[id name approval_condition_id keep_in_phase_condition_id])
    expect(scratch_connection.index_exists?(:admission_phases, :keep_in_phase_condition_id)).to be true
    expect(scratch_connection.select_values("SELECT keep_in_phase_condition_id FROM admission_phases")).to eq([nil])
  end
end
