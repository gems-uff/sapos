# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require_relative "support/admission_removal_checks"

# As opções de um campo do formulário da seleção deixam de poder vir de uma
# consulta SQL (#855): a lista é sempre a digitada.
#
# A migration não decide por quem usa a consulta: com algum campo de tipo que a
# lê e que a tenha, ligada ou só escrita, ela para antes de mudar o banco
# (AdmissionRemovalChecks). Sem uso, tira da configuração as chaves sem efeito.
class RemoveSqlOptionsFromFormFields < ActiveRecord::Migration[8.1]
  include AdmissionRemovalChecks

  def up
    abort_if_in_use(:sql_options)
    remove_from_configurations(SQL_KEYS)
  end

  # As chaves tiradas não tinham efeito, e a versão anterior funciona sem elas.
  def down
  end
end
