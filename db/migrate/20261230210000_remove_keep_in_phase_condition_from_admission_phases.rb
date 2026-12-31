# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require_relative "support/admission_removal_checks"

# A fase da seleção perde a segunda regra, a "Condição de não-reprovação"
# (#855): a consolidação passa a ter só duas saídas, aprovado e reprovado.
#
# A migration não decide por quem usa a regra: com alguma fase usando, ela para
# antes de mudar o banco (AdmissionRemovalChecks).
class RemoveKeepInPhaseConditionFromAdmissionPhases < ActiveRecord::Migration[8.1]
  include AdmissionRemovalChecks

  # As outras colunas que apontam para uma condição.
  REFERENCES = {
    admission_phases: :approval_condition_id, admission_committees: :form_condition_id,
    admission_report_configs: :form_condition_id, ranking_configs: :form_condition_id,
    ranking_machines: :form_condition_id,
  }.freeze

  def up
    abort_if_in_use(:keep_in_phase_condition)
    delete_unused_conditions
    remove_index :admission_phases, :keep_in_phase_condition_id
    remove_column :admission_phases, :keep_in_phase_condition_id
  end

  # A coluna volta vazia.
  def down
    add_column :admission_phases, :keep_in_phase_condition_id, :integer
    add_index :admission_phases, :keep_in_phase_condition_id
  end

  private
    # As condições "Nenhuma" que só esta coluna apontava, com as que restaram
    # dentro delas.
    def delete_unused_conditions
      elsewhere = REFERENCES.map do |table, column|
        "AND NOT EXISTS (SELECT 1 FROM #{table} other WHERE other.#{column} = form_conditions.id)"
      end
      ids = select_values(<<~SQL.squish)
        SELECT id FROM form_conditions WHERE parent_id IS NULL
        AND id IN (SELECT keep_in_phase_condition_id FROM admission_phases) #{elsewhere.join(" ")}
      SQL
      until ids.empty?
        children = select_values("SELECT id FROM form_conditions WHERE parent_id IN (#{ids.join(", ")})")
        execute("DELETE FROM form_conditions WHERE id IN (#{ids.join(", ")})")
        ids = children
      end
    end
end
