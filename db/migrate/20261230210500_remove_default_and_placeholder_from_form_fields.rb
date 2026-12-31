# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# O campo do formulário da seleção deixa de abrir já respondido ou com texto de
# exemplo (#855): saem da configuração "Valor padrão" (nas opções múltiplas,
# "Opções selecionadas por padrão") e "Placeholder".
#
# A migration não decide por quem usa: com algum campo que os tenha preenchidos,
# ela para antes de mudar o banco (abort_if_in_use). Sem uso, tira da
# configuração as chaves desligadas e vazias que a tela deixava.
#
# A configuração é um JSON guardado em texto. O SQL só a lê e grava; quem a
# interpreta é o Ruby, porque as funções de JSON diferem entre os bancos.
class RemoveDefaultAndPlaceholderFromFormFields < ActiveRecord::Migration[8.1]
  # O texto e a lista que respondem, sugerem ou explicam, e a marca que os liga.
  CONTENT_KEYS = %w[default default_values placeholder].freeze
  MARK_KEY = "default_check"
  KEYS = [*CONTENT_KEYS, MARK_KEY].freeze

  def up
    fields = fields_with_keys
    abort_if_in_use(fields)
    fields.each do |id, _, configuration|
      execute("UPDATE form_fields SET configuration = #{connection.quote(JSON.dump(configuration.except(*KEYS)))} WHERE id = #{id}")
    end
  end

  # As chaves tiradas não tinham efeito, e a versão anterior funciona sem elas.
  def down
  end

  private
    # [id, tipo, configuração] dos campos que têm alguma das chaves. A
    # configuração que não é um conjunto de chaves não tem o que tirar.
    def fields_with_keys
      select_rows(<<~SQL).filter_map do |id, type, text|
        SELECT id, field_type, configuration FROM form_fields
        WHERE configuration LIKE '%default%' OR configuration LIKE '%placeholder%' ORDER BY id
      SQL
        configuration = JSON.parse(text)
        [id.to_i, type, configuration] if configuration.is_a?(Hash) && configuration.keys.intersect?(KEYS)
      rescue JSON::ParserError
        nil
      end
    end

    # A marca sozinha, sem texto, só tem efeito em dois tipos: a caixa única
    # abre marcada, e a seleção não obrigatória abre em branco, e não na
    # primeira opção. A seleção obrigatória abre em branco de qualquer jeito.
    def in_use?(type, configuration)
      return true if configuration.values_at(*CONTENT_KEYS).any?(&:present?)
      return false if configuration[MARK_KEY].blank?

      type == "Checkbox Único" || (type == "Seleção" && configuration["required"].blank?)
    end

    def abort_if_in_use(fields)
      ids = fields.filter_map { |id, type, configuration| id if in_use?(type, configuration) }
      return if ids.empty?

      raise <<~MSG
        Campos de formulário da seleção com valor padrão ou placeholder: #{ids.size} (form_fields de id #{ids.join(", ")}).
        Esta versão remove as duas opções: nenhum campo abre mais já respondido nem com texto de exemplo na caixa.
        Nada foi alterado. Desfaça as migrações desta versão que já rodaram (rake db:rollback STEP=n),
        volte o código à versão anterior e, na configuração desses campos, apague o "Valor padrão" e o
        "Placeholder", com a marca desligada, e esvazie as "Opções selecionadas por padrão"; então atualize de novo.
        Antes de apagar:
        - a instrução ao candidato cabe na descrição do campo;
        - a opção que só existe entre as selecionadas por padrão precisa entrar em "Opções", ou some das respostas já dadas;
        - a seleção não obrigatória passa a abrir na primeira opção: se ela abria em branco, ponha no alto da lista
          uma opção como "Não informado", ou torne o campo obrigatório;
        - se a tela não mostra a opção, ela sobrou de outro tipo de campo: troque o tipo para vê-la, apague-a e volte o tipo.
        A remoção está explicada em https://github.com/gems-uff/sapos/issues/855
      MSG
    end
end
