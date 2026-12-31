# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261230210400_remove_sql_options_from_form_fields.rb")

# As opções por consulta SQL saem do sistema (#855). A migration limpa a
# configuração dos campos só quando nenhum usa a consulta; com uso, para antes
# de mudar o banco.
RSpec.describe RemoveSqlOptionsFromFormFields do
  before(:each) do
    scratch_connection.create_table(:form_fields) do |t|
      t.string :field_type
      t.text :configuration
    end
  end

  def field(id, configuration)
    scratch_insert(:form_fields, id: id, configuration: configuration.is_a?(Hash) ? JSON.dump(configuration) : configuration)
  end

  def configurations
    scratch_connection.select_rows("SELECT id, configuration FROM form_fields ORDER BY id").to_h
  end

  it "tira as chaves desligadas e vazias, e deixa o resto como está" do
    field(1, "values" => ["Opção \"a\"", "É"], "values_use_sql" => false, "values_sql" => "", "required" => true)
    field(2, "statuses" => ["Completo"], "statuses_use_sql" => false, "default_values_sql" => nil)

    run_migration(described_class, :up)

    expect(configurations.transform_values { |text| JSON.parse(text) }).to eq(
      1 => { "values" => ["Opção \"a\"", "É"], "required" => true }, 2 => { "statuses" => ["Completo"] }
    )
  end

  it "não toca no campo sem as chaves, mesmo que cite SQL ou não seja um JSON válido" do
    field(1, "html" => "Traga o diploma de curso de SQL", "values" => ["mysql"])
    field(2, "{ values_sql")
    field(3, "[\"values_sql\"]")
    field(4, nil)

    expect { run_migration(described_class, :up) }.not_to change { configurations }
  end

  {
    "ligada" => { "values_use_sql" => true, "values_sql" => "SELECT 1" },
    "ligada pelo texto que um envio mandou" => { "values_use_sql" => "1" },
    "escrita, com a marca desligada" => { "values_use_sql" => false, "values_sql" => "SELECT 1" },
    "nas opções selecionadas" => { "default_values_use_sql" => true },
    "nas situações da formação" => { "statuses_sql" => "SELECT 1" },
  }.each do |caso, configuration|
    it "para sem mudar nada com a consulta #{caso}" do
      field(1, "values" => ["A"], "values_use_sql" => false)
      field(7, configuration)

      expect { expect { run_migration(described_class, :up) }.to raise_error(/\(form_fields\): 1 \(id 7\)\..*issues\/855/m) }
        .not_to change { configurations }
    end
  end

  it "não altera nada na volta" do
    field(1, "values" => ["A"])

    expect { run_migration(described_class, :down) }.not_to change { configurations }
  end
end
