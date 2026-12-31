# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# A fase da seleção perde a segunda regra, a "Condição de não-reprovação"
# (#855): a consolidação passa a ter só duas saídas, aprovado e reprovado.
#
# A migration não decide por quem usa a regra: com alguma fase usando, ela para
# antes de mudar o banco (abort_if_in_use).
class RemoveKeepInPhaseConditionFromAdmissionPhases < ActiveRecord::Migration[8.1]
  def up
    abort_if_in_use
    remove_index :admission_phases, :keep_in_phase_condition_id
    remove_column :admission_phases, :keep_in_phase_condition_id
  end

  # A coluna volta vazia.
  def down
    add_column :admission_phases, :keep_in_phase_condition_id, :integer
    add_index :admission_phases, :keep_in_phase_condition_id
  end

  private
    # A regra vale quando a condição existe e não é a de modo "Nenhuma", que o
    # sistema já tratava como fase sem a regra.
    def abort_if_in_use
      ids = select_values(<<~SQL.squish)
        SELECT admission_phases.id FROM admission_phases
        INNER JOIN form_conditions ON form_conditions.id = admission_phases.keep_in_phase_condition_id
        WHERE COALESCE(form_conditions.mode, '') <> 'Nenhuma'
        ORDER BY admission_phases.id
      SQL
      return if ids.empty?

      raise <<~MSG
        Fases com "Condição de não-reprovação" preenchida: #{ids.size} (id #{ids.join(", ")}).
        Esta versão remove essa regra: quem não cumprir a condição de aprovação passa a ser reprovado.
        Nada foi apagado. Se a seleção pode ficar sem ela, tire-a dessas fases e rode a migração de novo:
          UPDATE admission_phases SET keep_in_phase_condition_id = NULL;
        Para continuar usando o recurso, desfaça as migrações desta versão que já rodaram
        (rake db:rollback STEP=n) antes de voltar o código à versão anterior.
        A remoção está explicada em https://github.com/gems-uff/sapos/issues/855
      MSG
    end
end
