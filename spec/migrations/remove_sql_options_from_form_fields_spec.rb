# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261230210400_remove_sql_options_from_form_fields.rb")

# As opções por consulta SQL saem do sistema (#855). A migration limpa a
# configuração dos campos só quando nenhum usa a consulta; com uso, para antes
# de mudar o banco.
RSpec.describe RemoveSqlOptionsFromFormFields do
  form_field = Admissions::FormField

  before(:each) do
    scratch_connection.create_table(:form_fields) do |t|
      t.string :field_type
      t.text :configuration
    end
  end

  def field(id, type, configuration)
    scratch_insert(:form_fields, id: id, field_type: type,
      configuration: configuration.is_a?(Hash) ? JSON.dump(configuration) : configuration)
  end

  def configurations
    scratch_connection.select_rows("SELECT id, configuration FROM form_fields ORDER BY id").to_h
  end

  it "tira as chaves desligadas e vazias, e deixa o resto como está" do
    field(1, form_field::SELECT, "values" => ["Opção \"a\"", "É"], "values_use_sql" => false, "values_sql" => "", "required" => true)
    field(2, form_field::SCHOLARITY, "statuses" => ["Completo"], "statuses_use_sql" => false, "default_values_sql" => nil)

    run_migration(described_class, :up)

    expect(configurations.transform_values { |text| JSON.parse(text) }).to eq(
      1 => { "values" => ["Opção \"a\"", "É"], "required" => true }, 2 => { "statuses" => ["Completo"] }
    )
  end

  it "não toca no campo sem as chaves, mesmo que cite SQL ou não seja um JSON válido" do
    field(1, form_field::HTML, "html" => "Traga o diploma de curso de SQL", "values" => ["mysql"])
    field(2, form_field::SELECT, "{ values_sql")
    field(3, form_field::SELECT, "[\"values_sql\"]")
    field(4, form_field::SELECT, nil)

    expect { run_migration(described_class, :up) }.not_to change { configurations }
  end

  # A tela guarda a configuração do tipo anterior, e o novo não a mostra nem lê.
  {
    "um texto" => [form_field::STRING, { "required" => true }],
    "um radio, na lista que só o checkbox múltiplo tem" => [form_field::RADIO, { "values" => ["A"] }, "default_values"],
    "um campo de aluno sem opções" => [form_field::STUDENT_FIELD, { "field" => "cpf" }],
  }.each do |caso, (type, configuration, list)|
    it "tira a consulta que sobrou de outro tipo em #{caso}" do
      list ||= "values"
      field(1, type, configuration.merge("#{list}_use_sql" => true, "#{list}_sql" => "SELECT 1"))

      run_migration(described_class, :up)

      expect(JSON.parse(configurations[1])).to eq(configuration)
    end
  end

  {
    "ligada" => [form_field::SELECT, { "values_use_sql" => true, "values_sql" => "SELECT 1" }],
    "ligada pelo texto que um envio mandou" => [form_field::RADIO, { "values_use_sql" => "1" }],
    "escrita, com a marca desligada" => [form_field::FILE, { "values_use_sql" => false, "values_sql" => "SELECT 1" }],
    "nas opções selecionadas" => [form_field::COLLECTION_CHECKBOX, { "default_values_use_sql" => true }],
    "nas situações da formação" => [form_field::SCHOLARITY, { "statuses_sql" => "SELECT 1" }],
    "nas situações dos cursos do aluno" => [form_field::STUDENT_FIELD, { "field" => "special_majors", "statuses_use_sql" => true }],
    "nas extensões da foto do aluno" => [form_field::STUDENT_FIELD, { "field" => "photo", "values_use_sql" => true }],
  }.each do |caso, (type, configuration)|
    it "para sem mudar nada com a consulta #{caso}" do
      field(1, form_field::SELECT, "values" => ["A"], "values_use_sql" => false)
      field(7, type, configuration)

      expect { expect { run_migration(described_class, :up) }.to raise_error(/\(form_fields\): 1 \(id 7\)\..*digite a segunda.*issues\/855/m) }
        .not_to change { configurations }
    end
  end

  it "não altera nada na volta" do
    field(1, form_field::SELECT, "values" => ["A"])

    expect { run_migration(described_class, :down) }.not_to change { configurations }
  end
end
