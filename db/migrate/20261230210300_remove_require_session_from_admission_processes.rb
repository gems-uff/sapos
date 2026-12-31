# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# O edital perde a marca "Fluxo com sessão" (#855): o código enviado por e-mail
# passa a ser a única forma de abrir o formulário de inscrição.
#
# A migration não decide por quem usa o fluxo sem código: com algum edital
# assim, ela para antes de mudar o banco (abort_if_in_use).
class RemoveRequireSessionFromAdmissionProcesses < ActiveRecord::Migration[8.1]
  def up
    abort_if_in_use
    remove_column :admission_processes, :require_session
  end

  # A coluna volta com a marca ligada, que é como todo edital passou a funcionar.
  def down
    add_column :admission_processes, :require_session, :boolean, default: true, null: false
  end

  private
    def abort_if_in_use
      ids = select_values(<<~SQL.squish)
        SELECT id FROM admission_processes
        WHERE require_session = #{connection.quoted_false}
        ORDER BY id
      SQL
      return if ids.empty?

      raise <<~MSG
        Editais com "Fluxo com sessão" desmarcado, abertos ou encerrados: #{ids.size} (id #{ids.join(", ")}).
        Esta versão remove o fluxo sem código: para abrir a inscrição, também a já enviada, o candidato
        informa o e-mail e o código que recebeu; o link sozinho deixa de bastar.
        Nada foi apagado. Se esses editais podem passar a pedir o código, ligue a marca e rode a migração
        de novo:
          UPDATE admission_processes SET require_session = 1;
        Para continuar usando o recurso, desfaça as migrações desta versão que já rodaram
        (rake db:rollback STEP=n) antes de voltar o código à versão anterior.
        A remoção está explicada em https://github.com/gems-uff/sapos/issues/855
      MSG
    end
end
