# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require_relative "support/admission_removal_checks"

# O campo do formulário da seleção deixa de abrir já respondido ou com texto de
# exemplo (#855): saem da configuração "Valor padrão" (nas opções múltiplas,
# "Opções selecionadas por padrão") e "Placeholder".
#
# A migration não decide por quem usa: com algum campo de tipo que os lê e que
# os tenha preenchidos, ela para antes de mudar o banco (AdmissionRemovalChecks).
# Sem uso, tira da configuração as chaves sem efeito.
class RemoveDefaultAndPlaceholderFromFormFields < ActiveRecord::Migration[8.1]
  include AdmissionRemovalChecks

  def up
    abort_if_in_use(:default_and_placeholder)
    remove_from_configurations(DEFAULT_KEYS)
  end

  # A versão anterior funciona sem as chaves tiradas. Só uma tinha efeito: a
  # marca da Seleção não obrigatória, sem a qual a lista volta a abrir na
  # primeira opção.
  def down
  end
end
