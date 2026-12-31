# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# A fase da seleção deixa de enviar ao candidato um segundo formulário depois da
# inscrição (#855). Sai a coluna da fase, e com ela o tipo "Candidato" das
# pendências e dos resultados de fase.
#
# A migration não decide por quem usa o recurso: com fase configurada ou com
# formulário já respondido, ela para antes de mudar o banco (abort_if_in_use).
#
# Sem uso, pode restar o que o sistema criou sozinho para uma fase que já teve o
# formulário e deixou de ter: pendência e formulário em branco. Essas linhas
# saem, porque o código não conhece mais o tipo delas, e a pendência em aberto
# impediria a candidatura de ficar pronta para consolidação.
class RemoveCandidateFormFromAdmissionPhases < ActiveRecord::Migration[8.1]
  MODE = "Candidato"

  def up
    abort_if_in_use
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
    # A fase usa o recurso quando o modelo de formulário escolhido existe.
    def abort_if_in_use
      phases = select_values(<<~SQL.squish)
        SELECT admission_phases.id FROM admission_phases
        INNER JOIN form_templates ON form_templates.id = admission_phases.candidate_form_id
        ORDER BY admission_phases.id
      SQL
      answered = select_values(<<~SQL.squish)
        SELECT admission_phase_results.id FROM admission_phase_results
        INNER JOIN filled_forms ON filled_forms.id = admission_phase_results.filled_form_id
        WHERE admission_phase_results.mode = '#{MODE}' AND filled_forms.is_filled = #{connection.quoted_true}
        ORDER BY admission_phase_results.id
      SQL
      return if phases.empty? && answered.empty?

      raise <<~MSG
        O segundo formulário preenchido pelo candidato numa fase está em uso, e esta versão o remove:
        - fases com "Formulário de candidato" escolhido: #{phases.size}#{" (id #{phases.join(", ")})" if phases.any?}
        - formulários já respondidos por candidatos (admission_phase_results de tipo "#{MODE}"): #{answered.size}
        Nada foi apagado. Se a seleção pode ficar sem ele e ninguém o respondeu, tire-o das fases e rode
        a migração de novo:
          UPDATE admission_phases SET candidate_form_id = NULL;
        Formulário já respondido deixaria de aparecer no sistema, e nenhuma tela o apaga: antes de
        atualizar, guarde as respostas (o relatório completo do edital as traz, na versão anterior) e
        escreva na issue abaixo.
        Para continuar usando o recurso, desfaça as migrações desta versão que já rodaram
        (rake db:rollback STEP=n) antes de voltar o código à versão anterior.
        A remoção está explicada em https://github.com/gems-uff/sapos/issues/855
      MSG
    end

    def delete_leftovers
      execute("DELETE FROM admission_pendencies WHERE mode = '#{MODE}'")
      forms = select_values("SELECT filled_form_id FROM admission_phase_results WHERE mode = '#{MODE}'").compact
      execute("DELETE FROM admission_phase_results WHERE mode = '#{MODE}'")
      return if forms.empty?

      ids = forms.join(", ")
      fields = "SELECT id FROM filled_form_fields WHERE filled_form_id IN (#{ids})"
      execute("DELETE FROM filled_form_field_scholarities WHERE filled_form_field_id IN (#{fields})")
      execute("DELETE FROM filled_form_fields WHERE filled_form_id IN (#{ids})")
      execute("DELETE FROM filled_forms WHERE id IN (#{ids})")
    end
end
