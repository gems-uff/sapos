# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261230210000_remove_keep_in_phase_condition_from_admission_phases.rb")

# A segunda regra da fase sai do sistema (#855). A migration apaga a coluna só
# quando nenhuma fase a usa; com uso, para antes de mudar o banco.
RSpec.describe RemoveKeepInPhaseConditionFromAdmissionPhases do
  before(:each) do
    scratch_connection.create_table(:form_conditions) { |t| t.string :mode }
    scratch_connection.create_table(:admission_phases) do |t|
      t.string :name
      t.integer :keep_in_phase_condition_id
      t.index :keep_in_phase_condition_id
    end
    scratch_insert(:form_conditions, id: 1, mode: "Condição")
    scratch_insert(:form_conditions, id: 2, mode: "Nenhuma")
    scratch_insert(:admission_phases, id: 10, name: "Sem regra", keep_in_phase_condition_id: nil)
  end

  it "tira a coluna quando nenhuma fase tem a regra" do
    run_migration(described_class, :up)

    expect(scratch_columns(:admission_phases)).to eq(%w[id name])
    expect(scratch_count(:admission_phases)).to eq(1)
  end

  it "não conta como uso a condição de modo Nenhuma nem a que já foi apagada" do
    scratch_insert(:admission_phases, id: 11, name: "Nenhuma", keep_in_phase_condition_id: 2)
    scratch_insert(:admission_phases, id: 12, name: "Apagada", keep_in_phase_condition_id: 99)

    run_migration(described_class, :up)

    expect(scratch_columns(:admission_phases)).to eq(%w[id name])
  end

  it "para sem mudar nada quando há fase com a regra, dizendo quais" do
    scratch_insert(:admission_phases, id: 13, name: "Com regra", keep_in_phase_condition_id: 1)
    scratch_insert(:admission_phases, id: 14, name: "Outra", keep_in_phase_condition_id: 1)

    expect { run_migration(described_class, :up) }
      .to raise_error(/Fases que a têm: 2 \(id 13, 14\)\..*issues\/855/m)
    expect(scratch_columns(:admission_phases)).to include("keep_in_phase_condition_id")
    expect(scratch_count(:admission_phases)).to eq(3)
  end

  it "repõe a coluna vazia na volta" do
    run_migration(described_class, :up)
    run_migration(described_class, :down)

    expect(scratch_columns(:admission_phases)).to eq(%w[id name keep_in_phase_condition_id])
    expect(scratch_connection.index_exists?(:admission_phases, :keep_in_phase_condition_id)).to be true
    expect(scratch_connection.select_values("SELECT keep_in_phase_condition_id FROM admission_phases")).to eq([nil])
  end
end
