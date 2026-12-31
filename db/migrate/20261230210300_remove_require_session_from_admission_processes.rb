# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require_relative "support/admission_removal_checks"

# O edital perde a marca "Fluxo com sessão" (#855): o código enviado por e-mail
# passa a ser a única forma de abrir o formulário de inscrição.
#
# A migration não decide por quem usa o fluxo sem código: com algum edital
# assim, ela para antes de mudar o banco (AdmissionRemovalChecks).
class RemoveRequireSessionFromAdmissionProcesses < ActiveRecord::Migration[8.1]
  include AdmissionRemovalChecks

  def up
    abort_if_in_use(:require_session)
    remove_column :admission_processes, :require_session
  end

  # A coluna volta com a marca ligada, que é como todo edital passou a funcionar.
  def down
    add_column :admission_processes, :require_session, :boolean, default: true, null: false
  end
end
