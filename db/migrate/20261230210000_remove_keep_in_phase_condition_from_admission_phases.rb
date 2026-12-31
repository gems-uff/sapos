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

  def up
    abort_if_in_use(:keep_in_phase_condition)
    remove_index :admission_phases, :keep_in_phase_condition_id
    remove_column :admission_phases, :keep_in_phase_condition_id
  end

  # A coluna volta vazia.
  def down
    add_column :admission_phases, :keep_in_phase_condition_id, :integer
    add_index :admission_phases, :keep_in_phase_condition_id
  end
end
