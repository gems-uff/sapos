# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require_relative "support/admission_removal_checks"

# O candidato deixa de ver, na página da inscrição, os pareceres, o cálculo da
# nota e a posição no ranking (#855). Saem as quatro marcas que os mostravam:
# três na fase, uma na configuração de ranking.
#
# A migration não decide por quem usa as marcas: com alguma ligada, ela para
# antes de mudar o banco (AdmissionRemovalChecks).
class RemoveCandidateCanSeeFlags < ActiveRecord::Migration[8.1]
  include AdmissionRemovalChecks

  def up
    abort_if_in_use(:candidate_can_see_flags)
    FLAGS.each { |table, columns| remove_columns table, *columns }
  end

  # As colunas voltam com as marcas desligadas.
  def down
    FLAGS.each do |table, columns|
      columns.each { |column| add_column table, column, :boolean, default: false, null: false }
    end
  end
end
