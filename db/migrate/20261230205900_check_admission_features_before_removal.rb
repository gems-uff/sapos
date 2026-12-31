# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require_relative "support/admission_removal_checks"

# Seis recursos da seleção de alunos saem do sistema (#855), um por migration, a
# seguir desta. Em MariaDB a coluna derrubada não volta quando uma migration
# seguinte aborta, e o código anterior quebraria sobre o banco pela metade. Por
# isso esta confere os seis antes da primeira remoção: com algum em uso, para e
# lista todos. Não muda nada no banco.
class CheckAdmissionFeaturesBeforeRemoval < ActiveRecord::Migration[8.1]
  include AdmissionRemovalChecks

  def up
    abort_if_any_in_use
  end

  def down
  end
end
