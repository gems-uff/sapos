# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require_relative "support/admission_removal_checks"

# A fase da seleção deixa de enviar ao candidato um segundo formulário depois da
# inscrição (#855). Sai a coluna da fase, e com ela o tipo "Candidato" das
# pendências e dos resultados de fase.
#
# A migration não decide por quem usa o recurso: com fase configurada ou com
# resposta gravada, ela para antes de mudar o banco (AdmissionRemovalChecks).
#
# Sem uso, pode restar o que o sistema criou sozinho para uma fase que já teve o
# formulário e deixou de ter: pendência e formulário em branco. Essas linhas
# saem, porque o código não conhece mais o tipo delas, e a pendência em aberto
# impediria a candidatura de ficar pronta para consolidação.
class RemoveCandidateFormFromAdmissionPhases < ActiveRecord::Migration[8.1]
  include AdmissionRemovalChecks

  def up
    abort_if_in_use(:candidate_form)
    delete_leftovers
    remove_index :admission_phases, :candidate_form_id
    remove_column :admission_phases, :candidate_form_id
  end

  # A coluna volta vazia.
  def down
    add_column :admission_phases, :candidate_form_id, :integer
    add_index :admission_phases, :candidate_form_id
  end

  private
    def delete_leftovers
      execute("DELETE FROM admission_pendencies WHERE mode = '#{CANDIDATE_MODE}'")
      forms = select_values("SELECT filled_form_id FROM admission_phase_results WHERE mode = '#{CANDIDATE_MODE}'").compact
      execute("DELETE FROM admission_phase_results WHERE mode = '#{CANDIDATE_MODE}'")
      say "formulários de candidato em branco apagados: #{forms.size}"
      return if forms.empty?

      ids = forms.join(", ")
      fields = "SELECT id FROM filled_form_fields WHERE filled_form_id IN (#{ids})"
      execute("DELETE FROM filled_form_field_scholarities WHERE filled_form_field_id IN (#{fields})")
      execute("DELETE FROM filled_form_fields WHERE filled_form_id IN (#{ids})")
      execute("DELETE FROM filled_forms WHERE id IN (#{ids})")
    end
end
