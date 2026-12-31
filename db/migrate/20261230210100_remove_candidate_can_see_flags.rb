# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# O candidato deixa de ver, na página da inscrição, os pareceres, o cálculo da
# nota e a posição no ranking (#855). Saem as quatro marcas que os mostravam:
# três na fase, uma na configuração de ranking.
#
# A migration não decide por quem usa as marcas: com alguma ligada, ela para
# antes de mudar o banco (abort_if_in_use).
class RemoveCandidateCanSeeFlags < ActiveRecord::Migration[8.1]
  FLAGS = {
    admission_phases: %i[candidate_can_see_member candidate_can_see_shared candidate_can_see_consolidation],
    ranking_configs: %i[candidate_can_see],
  }.freeze

  def up
    abort_if_in_use
    FLAGS.each { |table, columns| remove_columns table, *columns }
  end

  # As colunas voltam com as marcas desligadas.
  def down
    FLAGS.each do |table, columns|
      columns.each { |column| add_column table, column, :boolean, default: false, null: false }
    end
  end

  private
    def abort_if_in_use
      phases = ids_with_flag_on(:admission_phases)
      rankings = ids_with_flag_on(:ranking_configs)
      return if phases.empty? && rankings.empty?

      raise <<~MSG
        Há marcas ligadas que mostram ao candidato o trabalho da comissão, e esta versão as remove:
        - fases com "Candidato pode ver preenchimento de ...": #{describe_ids(phases)}
        - configurações de ranking com "Candidato pode ver posição": #{describe_ids(rankings)}
        Nada foi apagado. Se o candidato pode deixar de ver pareceres, consolidação e posição na página
        da inscrição, desligue as marcas e rode a migração de novo:
          UPDATE admission_phases SET candidate_can_see_member = 0, candidate_can_see_shared = 0,
            candidate_can_see_consolidation = 0;
          UPDATE ranking_configs SET candidate_can_see = 0;
        Para continuar usando o recurso, desfaça as migrações desta versão que já rodaram
        (rake db:rollback STEP=n) antes de voltar o código à versão anterior.
        A remoção está explicada em https://github.com/gems-uff/sapos/issues/855
      MSG
    end

    def ids_with_flag_on(table)
      on = FLAGS.fetch(table).map { |column| "#{column} = #{connection.quoted_true}" }.join(" OR ")
      select_values("SELECT id FROM #{table} WHERE #{on} ORDER BY id")
    end

    def describe_ids(ids)
      ids.empty? ? "nenhuma" : "#{ids.size} (id #{ids.join(", ")})"
    end
end
