# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261230210300_remove_require_session_from_admission_processes.rb")

# O fluxo de inscrição sem código sai do sistema (#855). A migration apaga a
# coluna só quando todo edital usa o código; senão, para antes de mudar o banco.
RSpec.describe RemoveRequireSessionFromAdmissionProcesses do
  before(:each) do
    scratch_connection.create_table(:admission_processes) do |t|
      t.string :name
      t.boolean :require_session, default: true, null: false
    end
    scratch_insert(:admission_processes, id: 1, name: "Com código", require_session: true)
  end

  it "tira a coluna quando todo edital usa o código" do
    run_migration(described_class, :up)

    expect(scratch_columns(:admission_processes)).to eq(%w[id name])
    expect(scratch_count(:admission_processes)).to eq(1)
  end

  it "para sem mudar nada quando há edital sem o código, dizendo quais" do
    scratch_insert(:admission_processes, id: 7, name: "Sem código", require_session: false)
    scratch_insert(:admission_processes, id: 9, name: "Outro", require_session: false)

    expect { run_migration(described_class, :up) }.to raise_error(/encerrados: 2 \(id 7, 9\)\..*issues\/855/m)
    expect(scratch_columns(:admission_processes)).to include("require_session")
    expect(scratch_count(:admission_processes)).to eq(3)
  end

  it "repõe a coluna, com a marca ligada, na volta" do
    run_migration(described_class, :up)
    run_migration(described_class, :down)

    expect(scratch_columns(:admission_processes)).to include("require_session")
    expect(scratch_connection.select_value("SELECT require_session FROM admission_processes").to_i).to eq(1)
  end
end
