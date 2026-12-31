# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# As opções de um campo do formulário da seleção deixam de poder vir de uma
# consulta SQL (#855): a lista é sempre a digitada.
#
# A migration não decide por quem usa a consulta: com algum campo que a tenha,
# ligada ou só escrita, ela para antes de mudar o banco (abort_if_in_use). Sem
# uso, tira da configuração as chaves desligadas e vazias que a tela deixava.
#
# A configuração é um JSON guardado em texto. O SQL só a lê e grava; quem a
# interpreta é o Ruby, porque as funções de JSON diferem entre os bancos.
class RemoveSqlOptionsFromFormFields < ActiveRecord::Migration[8.1]
  # As listas que aceitavam consulta, cada uma com a marca que a ligava e o texto.
  KEYS = %w[values default_values statuses].flat_map { |list| ["#{list}_use_sql", "#{list}_sql"] }.freeze

  def up
    fields = fields_with_sql_keys
    abort_if_in_use(fields)
    fields.each do |id, configuration|
      execute("UPDATE form_fields SET configuration = #{connection.quote(JSON.dump(configuration.except(*KEYS)))} WHERE id = #{id}")
    end
  end

  # As chaves tiradas estavam vazias, e a versão anterior funciona sem elas.
  def down
  end

  private
    # [id, configuração] dos campos que têm alguma das chaves. A configuração
    # que não é um conjunto de chaves não tem o que tirar.
    def fields_with_sql_keys
      select_rows("SELECT id, configuration FROM form_fields WHERE configuration LIKE '%sql%' ORDER BY id").filter_map do |id, text|
        configuration = JSON.parse(text)
        [id.to_i, configuration] if configuration.is_a?(Hash) && configuration.keys.intersect?(KEYS)
      rescue JSON::ParserError
        nil
      end
    end

    def abort_if_in_use(fields)
      ids = fields.filter_map { |id, configuration| id if configuration.values_at(*KEYS).any?(&:present?) }
      return if ids.empty?

      raise <<~MSG
        Campos de formulário da seleção com opções por consulta SQL: #{ids.size} (form_fields de id #{ids.join(", ")}).
        Esta versão remove a consulta: as opções passam a ser sempre as digitadas na configuração do campo.
        Nada foi alterado. Desfaça as migrações desta versão que já rodaram (rake db:rollback STEP=n),
        volte o código à versão anterior e, na configuração desses campos, digite as opções, apague o
        texto da consulta e desmarque "Popular ... com SQL"; então atualize de novo.
        A remoção está explicada em https://github.com/gems-uff/sapos/issues/855
      MSG
    end
end
