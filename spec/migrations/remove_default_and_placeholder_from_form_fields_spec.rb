# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261230210500_remove_default_and_placeholder_from_form_fields.rb")

# O valor padrão e o placeholder dos campos saem do sistema (#855). A migration
# limpa a configuração só quando nenhum campo os usa; com uso, para antes de
# mudar o banco.
RSpec.describe RemoveDefaultAndPlaceholderFromFormFields do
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
    field(1, form_field::STRING, "required" => true, "default" => "", "placeholder" => "")
    field(2, form_field::SELECT, "values" => ["Opção \"a\"", "É"], "default" => nil, "default_check" => false)
    field(3, form_field::COLLECTION_CHECKBOX, "values" => ["A"], "default_values" => [], "maxselection" => "2")
    field(4, form_field::SINGLE_CHECKBOX, "default_check" => false)

    run_migration(described_class, :up)

    expect(configurations.transform_values { |text| JSON.parse(text) }).to eq(
      1 => { "required" => true }, 2 => { "values" => ["Opção \"a\"", "É"] },
      3 => { "values" => ["A"], "maxselection" => "2" }, 4 => {}
    )
  end

  it "tira a marca ligada sem texto onde ela não muda como o campo abre" do
    field(1, form_field::SELECT, "values" => ["A"], "required" => true, "default_check" => true, "default" => "")
    field(2, form_field::RADIO, "values" => ["A"], "default_check" => true)
    # A que abria em branco por causa da marca: toda seleção abre em branco.
    field(3, form_field::SELECT, "values" => ["A"], "default_check" => true, "default" => "")

    run_migration(described_class, :up)

    expect(configurations.transform_values { |text| JSON.parse(text) }).to eq(
      1 => { "values" => ["A"], "required" => true }, 2 => { "values" => ["A"] }, 3 => { "values" => ["A"] }
    )
  end

  it "não toca no campo sem as chaves, mesmo que as cite ou não seja um JSON válido" do
    field(1, form_field::HTML, "html" => "O placeholder default")
    field(2, form_field::STRING, "{ default")
    field(3, form_field::STRING, "[\"default\"]")
    field(4, form_field::STRING, nil)

    expect { run_migration(described_class, :up) }.not_to change { configurations }
  end

  # A tela guarda a configuração do tipo anterior, e o novo não a mostra nem lê.
  it "tira o que sobrou de outro tipo, mesmo preenchido" do
    field(1, form_field::CITY, "required" => true, "default" => "A", "placeholder" => "B")
    field(2, form_field::TEXT, "rows" => "3", "placeholder" => "B", "default_check" => true)

    run_migration(described_class, :up)

    expect(configurations.transform_values { |text| JSON.parse(text) }).to eq(1 => { "required" => true }, 2 => { "rows" => "3" })
  end

  {
    "valor padrão num texto" => [form_field::STRING, { "default" => "A" }],
    "placeholder" => [form_field::NUMBER, { "placeholder" => "Ex.: 10" }],
    "valor padrão numa seleção, com a marca desligada" => [form_field::SELECT, { "default" => "A", "default_check" => false }],
    "valor padrão num radio" => [form_field::RADIO, { "default" => "A" }],
    "opções selecionadas por padrão" => [form_field::COLLECTION_CHECKBOX, { "default_values" => ["A"] }],
    "caixa única que abre marcada" => [form_field::SINGLE_CHECKBOX, { "default_check" => true }],
  }.each do |caso, (type, configuration)|
    it "para sem mudar nada com #{caso}" do
      field(1, form_field::STRING, "default" => "")
      field(7, type, configuration)

      expect { expect { run_migration(described_class, :up) }.to raise_error(/\(form_fields\): 1 \(id 7\)\..*issues\/855/m) }
        .not_to change { configurations }
    end
  end

  it "não altera nada na volta" do
    field(1, form_field::STRING, "required" => true)

    expect { run_migration(described_class, :down) }.not_to change { configurations }
  end
end
