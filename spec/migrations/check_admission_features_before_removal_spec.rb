# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261230205900_check_admission_features_before_removal.rb")

# Antes da primeira das seis remoções da #855, a conferência diz de uma vez tudo
# o que está em uso, e não deixa nenhuma começar. O que conta como uso de cada
# recurso está nos specs das remoções, que usam as mesmas conferências.
RSpec.describe CheckAdmissionFeaturesBeforeRemoval do
  # recurso => o que o põe em uso, e o que a mensagem diz dele
  usos = {
    keep_in_phase_condition: [
      ->(spec) { spec.scratch_insert(:admission_phases, id: 7, keep_in_phase_condition_id: 1) }, /Condição de não-reprovação.*: 1 \(id 7\)\./m
    ],
    candidate_can_see_flags: [
      ->(spec) { spec.scratch_insert(:ranking_configs, id: 7, candidate_can_see: true) }, /Marcas que mostram.*posição": 1 \(id 7\)\./m
    ],
    candidate_form: [
      ->(spec) { spec.scratch_insert(:admission_phases, id: 7, candidate_form_id: 1) }, /Segundo formulário.*escolhido: 1 \(id 7\)\./m
    ],
    require_session: [
      ->(spec) { spec.scratch_insert(:admission_processes, id: 7, require_session: false) }, /sem o código.*encerrados: 1 \(id 7\)\./m
    ],
    sql_options: [
      ->(spec) { spec.campo("values_use_sql" => true) }, /consulta SQL.*\(form_fields\): 1 \(id 7\)\./m
    ],
    default_and_placeholder: [
      ->(spec) { spec.campo("default" => "A") }, /Valor padrão.*\(form_fields\): 1 \(id 7\)\./m
    ],
  }

  before(:each) do
    scratch_connection.create_table(:form_conditions) { |t| t.string :mode }
    scratch_connection.create_table(:form_templates) { |t| t.string :name }
    scratch_connection.create_table(:admission_phases) do |t|
      t.integer :keep_in_phase_condition_id
      t.integer :candidate_form_id
      described_class::FLAGS[:admission_phases].each { |flag| t.boolean flag, default: false, null: false }
    end
    scratch_connection.create_table(:ranking_configs) { |t| t.boolean :candidate_can_see, default: false, null: false }
    scratch_connection.create_table(:admission_processes) { |t| t.boolean :require_session, default: true, null: false }
    scratch_connection.create_table(:admission_phase_results) do |t|
      t.string :mode
      t.integer :filled_form_id
    end
    scratch_connection.create_table(:filled_forms) { |t| t.boolean :is_filled, default: false, null: false }
    scratch_connection.create_table(:filled_form_fields) do |t|
      t.integer :filled_form_id
      t.integer :form_field_id
      %i[value list file].each { |column| t.string column }
    end
    scratch_connection.create_table(:filled_form_field_scholarities) { |t| t.integer :filled_form_field_id }
    scratch_connection.create_table(:form_fields) do |t|
      t.string :field_type
      t.text :configuration
    end

    # Cada tabela com uma linha que não usa nada.
    scratch_insert(:form_conditions, id: 1, mode: "Condição")
    scratch_insert(:form_templates, id: 1, name: "Complemento")
    %i[admission_phases ranking_configs admission_processes].each { |table| scratch_insert(table, id: 1) }
    scratch_insert(:form_fields, id: 1, field_type: Admissions::FormField::STRING, configuration: "{}")
  end

  def campo(configuracao)
    scratch_insert(:form_fields, id: 7, field_type: Admissions::FormField::SELECT, configuration: JSON.dump(configuracao))
  end

  # Todas as linhas e colunas do banco.
  def banco
    scratch_connection.tables.sort.index_with { |table| scratch_connection.select_all("SELECT * FROM #{table}").to_a }
  end

  def mensagem
    run_migration(described_class, :up)
    nil
  rescue RuntimeError => erro
    erro.message
  end

  it "não faz nada, nem na volta, quando nenhum recurso está em uso" do
    expect { expect(mensagem).to be_nil }.not_to change { banco }
    expect { run_migration(described_class, :down) }.not_to change { banco }
  end

  it "confere todos os recursos que as migrations removem" do
    removidos = Rails.root.glob("db/migrate/20261230210*.rb").map { |arquivo| arquivo.read[/abort_if_in_use\(:(\w+)\)/, 1] }

    expect(removidos).to eq(described_class::FEATURES.map(&:to_s))
    expect(usos.keys).to eq(described_class::FEATURES)
  end

  usos.each do |recurso, (usar, dito)|
    it "para e diz só o que está em uso: #{recurso}" do
      usar.call(self)

      expect { expect(mensagem).to match(dito).and include("(1). Nada foi removido", "issues/855") }.not_to change { banco }
      expect(mensagem.scan(/^\d\. /)).to eq(["1. "])
      expect(mensagem).not_to include("db:rollback")
    end
  end

  it "lista todos de uma vez quando há mais de um em uso" do
    usos.values_at(:keep_in_phase_condition, :require_session).each { |usar, _| usar.call(self) }

    expect(mensagem).to match(/\(2\)\. Nada foi removido.*^1\. "Condição de não-reprovação".*^2\. Inscrição sem o código/m)
  end
end
