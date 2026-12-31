# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Banco descartável, em memória, para exercitar migration que muda coluna. No
# banco da suíte ela não serve: a coluna que ela tira já não existe no
# db/schema.rb, e em MariaDB o DDL confirma a transação do exemplo, que deixaria
# o esquema e os dados mudados para os exemplos seguintes. É sempre SQLite,
# também quando a suíte roda em MariaDB.
module MigrationScratchHelpers
  def scratch_connection
    @scratch_connection ||= ActiveRecord::ConnectionAdapters.resolve("sqlite3").new(database: ":memory:")
  end

  def run_migration(migration_class, direction)
    migration = migration_class.new
    migration.verbose = false
    migration.exec_migration(scratch_connection, direction)
  end

  def scratch_insert(table, attributes)
    columns = attributes.keys.map { |name| scratch_connection.quote_column_name(name) }
    values = attributes.values.map { |value| scratch_connection.quote(value) }
    scratch_connection.execute("INSERT INTO #{table} (#{columns.join(", ")}) VALUES (#{values.join(", ")})")
  end

  # Os editais, com as fases, os rankings e as candidaturas de cada um, como as
  # conferências da seleção de alunos os leem. O bloco acrescenta colunas ao
  # edital.
  def scratch_admission_processes
    scratch_connection.create_table(:admission_processes) do |t|
      t.string :name
      %i[start_date end_date edit_date].each { |column| t.date column }
      yield t if block_given?
    end
    scratch_connection.create_table(:admission_applications) do |t|
      t.string :name, :status
      t.integer :admission_process_id, :filled_form_id
    end
    scratch_connection.create_table(:filled_forms) { |t| t.boolean :is_filled, default: false, null: false }
    scratch_connection.create_table(:admission_process_phases) { |t| t.integer :admission_process_id, :admission_phase_id }
    scratch_connection.create_table(:admission_process_rankings) { |t| t.integer :admission_process_id, :ranking_config_id }
  end

  def scratch_columns(table)
    scratch_connection.columns(table).map(&:name)
  end

  def scratch_count(table)
    scratch_connection.select_value("SELECT COUNT(*) FROM #{table}")
  end
end

RSpec.configure do |config|
  config.include MigrationScratchHelpers, file_path: %r{spec/migrations/}
  config.after(:each, file_path: %r{spec/migrations/}) { @scratch_connection&.disconnect! }
end
