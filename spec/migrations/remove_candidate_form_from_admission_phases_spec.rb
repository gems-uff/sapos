# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261230210200_remove_candidate_form_from_admission_phases.rb")

# O segundo formulário do candidato, pedido numa fase, sai do sistema (#855). A
# migration apaga a coluna só sem fase configurada e sem resposta gravada;
# com uso, para antes de mudar o banco.
RSpec.describe RemoveCandidateFormFromAdmissionPhases do
  tables = %i[admission_pendencies admission_phase_results filled_forms filled_form_fields filled_form_field_scholarities]

  before(:each) do
    scratch_admission_processes
    scratch_connection.create_table(:form_templates) { |t| t.string :name }
    scratch_connection.create_table(:admission_phases) do |t|
      t.string :name
      t.integer :candidate_form_id
      t.index :candidate_form_id
    end
    scratch_connection.create_table(:admission_pendencies) { |t| t.string :mode }
    scratch_connection.create_table(:admission_phase_results) do |t|
      t.string :mode
      t.integer :filled_form_id
    end
    scratch_connection.create_table(:filled_forms) { |t| t.boolean :is_filled, default: false, null: false }
    scratch_connection.create_table(:form_fields) { |t| t.string :field_type }
    scratch_connection.create_table(:filled_form_fields) do |t|
      t.integer :filled_form_id
      t.integer :form_field_id
      %i[value list file].each { |column| t.string column }
    end
    scratch_connection.create_table(:filled_form_field_scholarities) { |t| t.integer :filled_form_field_id }

    scratch_insert(:form_templates, id: 1, name: "Complemento")
    scratch_insert(:admission_phases, id: 10, name: "Fase", candidate_form_id: nil)
    scratch_insert(:admission_pendencies, id: 1, mode: "Compartilhado")
    result(1, "Compartilhado", filled: true)
  end

  # Um resultado de fase com o formulário, um campo (do tipo e com a resposta
  # dados) e uma formação, de mesmo id.
  def result(id, mode, filled:, scholarity: true, type: Admissions::FormField::STRING, **answer)
    scratch_insert(:filled_forms, id: id, is_filled: filled)
    scratch_insert(:form_fields, id: id, field_type: type)
    scratch_insert(:filled_form_fields, id: id, filled_form_id: id, form_field_id: id, **answer)
    scratch_insert(:filled_form_field_scholarities, id: id, filled_form_field_id: scholarity ? id : 0)
    scratch_insert(:admission_phase_results, id: id, mode: mode, filled_form_id: id)
  end

  define_method(:counts) { tables.map { |table| scratch_count(table) } }

  it "tira a coluna quando nenhuma fase tem o formulário" do
    scratch_insert(:admission_phases, id: 11, name: "Modelo apagado", candidate_form_id: 99)

    run_migration(described_class, :up)

    expect(scratch_columns(:admission_phases)).to eq(%w[id name])
    expect(scratch_count(:admission_phases)).to eq(2)
    expect(counts).to all(eq(1))
  end

  it "apaga o que restou em branco de uma fase que já teve o formulário, e só isso" do
    scratch_insert(:admission_pendencies, id: 2, mode: "Candidato")
    result(2, "Candidato", filled: false, scholarity: false)
    result(3, "Consolidação", filled: false, value: "da comissão")
    migration = described_class.new
    allow(migration).to receive(:say)

    migration.exec_migration(scratch_connection, :up)

    expect(migration).to have_received(:say).with("formulários de candidato em branco apagados: 1")
    expect(counts).to eq([1, 2, 2, 2, 3])
    expect(scratch_connection.select_values("SELECT id FROM filled_forms ORDER BY id")).to eq([1, 3])
  end

  it "para sem mudar nada quando há fase com o formulário" do
    scratch_insert(:admission_phases, id: 12, name: "Com formulário", candidate_form_id: 1)
    scratch_insert(:admission_pendencies, id: 2, mode: "Candidato")

    expect { run_migration(described_class, :up) }.to raise_error(/escolhido: 1 \(id 12\); em edital aberto hoje: 0\.$.*enviou \(admission_phase_results\): 0\.$.*gravado: 0\.$.*issues\/855/m)
    expect(scratch_columns(:admission_phases)).to include("candidate_form_id")
    expect(counts).to eq([2, 1, 1, 1, 1])
  end

  it "para sem mudar nada quando há formulário respondido, mesmo sem fase configurada" do
    result(2, "Candidato", filled: true)

    expect { run_migration(described_class, :up) }.to raise_error(/escolhido: 0; em edital aberto hoje: 0\.$.*enviou \(admission_phase_results\): 1 \(id 2\)\.$.*gravado: 0\.$/m)
    expect(scratch_columns(:admission_phases)).to include("candidate_form_id")
    expect(counts).to eq([1, 2, 2, 2, 2])
  end

  {
    "texto" => { value: "resposta" },
    "arquivo" => { type: Admissions::FormField::FILE, file: "abc.pdf" },
    "opção marcada" => { type: Admissions::FormField::COLLECTION_CHECKBOX, list: YAML.dump(["", "A"]) },
    "caixa marcada" => { type: Admissions::FormField::SINGLE_CHECKBOX, value: "1" },
    "formação" => { type: Admissions::FormField::SCHOLARITY, scholarity: true },
  }.each do |caso, answer|
    it "para sem mudar nada quando há #{caso} em formulário não enviado" do
      result(2, "Candidato", filled: false, **answer.reverse_merge(scholarity: false))

      expect { run_migration(described_class, :up) }.to raise_error(/enviou \(admission_phase_results\): 0\.$.*gravado: 1 \(id 2\)\.$/m)
      expect(counts).to eq([1, 2, 2, 2, 2])
    end
  end

  {
    "caixa desmarcada" => { type: Admissions::FormField::SINGLE_CHECKBOX, value: "0" },
    "lista sem marcação" => { type: Admissions::FormField::COLLECTION_CHECKBOX, list: YAML.dump([""]) },
    "cidade só com os separadores" => { type: Admissions::FormField::CITY, value: " <$>  <$> " },
    "texto vazio" => { value: "" },
  }.each do |caso, answer|
    it "não conta como resposta #{caso}" do
      result(2, "Candidato", filled: false, scholarity: false, **answer)

      run_migration(described_class, :up)

      expect(scratch_connection.select_values("SELECT id FROM filled_forms")).to eq([1])
    end
  end

  it "repõe a coluna vazia na volta" do
    run_migration(described_class, :up)
    run_migration(described_class, :down)

    expect(scratch_columns(:admission_phases)).to eq(%w[id name candidate_form_id])
    expect(scratch_connection.index_exists?(:admission_phases, :candidate_form_id)).to be true
  end
end
