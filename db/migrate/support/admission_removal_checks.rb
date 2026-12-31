# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# O que conta como uso de cada recurso da seleção de alunos que a #855 remove, e
# o que quem o usa faz para seguir. Serve à conferência que roda antes de todas
# as remoções (20261230205900) e à de cada remoção, para que as duas nunca
# discordem. Não é migration: o nome sem número a deixa fora do db:migrate.
#
# Só SQL, sem model da aplicação. A configuração de um campo é um JSON guardado
# em texto; quem a interpreta é o Ruby, porque as funções de JSON diferem entre
# os bancos.
module AdmissionRemovalChecks
  FEATURES = %i[
    keep_in_phase_condition candidate_can_see_flags candidate_form require_session sql_options default_and_placeholder
  ].freeze

  FLAGS = {
    admission_phases: %i[candidate_can_see_member candidate_can_see_shared candidate_can_see_consolidation],
    ranking_configs: %i[candidate_can_see],
  }.freeze

  CANDIDATE_MODE = "Candidato"

  # As listas que cada tipo de campo podia buscar por consulta. O Campo de Aluno
  # depende do atributo escolhido.
  SQL_LISTS = {
    "Seleção" => %w[values], "Radio" => %w[values], "Arquivo" => %w[values],
    "Checkbox Múltiplo" => %w[values default_values], "Formações" => %w[values statuses],
  }.freeze
  STUDENT_SQL_LISTS = { "photo" => %w[values], "special_majors" => %w[values statuses] }.freeze
  SQL_KEYS = %w[values default_values statuses].flat_map { |list| ["#{list}_use_sql", "#{list}_sql"] }.freeze

  # As chaves com que cada tipo de campo abria respondido ou com texto de exemplo.
  DEFAULT_CONTENT = {
    "Texto" => %w[default placeholder], "Número" => %w[default placeholder], "Data" => %w[default placeholder],
    "Texto longo" => %w[default], "Seleção" => %w[default], "Radio" => %w[default],
    "Checkbox Múltiplo" => %w[default_values],
  }.freeze
  DEFAULT_KEYS = %w[default default_values placeholder default_check].freeze

  ISSUE = "A remoção está explicada em https://github.com/gems-uff/sapos/issues/855"

  private
    # Antes da primeira remoção: tudo o que está em uso, de uma vez.
    def abort_if_any_in_use
      items = FEATURES.filter_map { |feature| send(:"#{feature}_in_use") }
      return if items.empty?

      raise [
        "A seleção de alunos usa recursos que esta versão remove (#{items.size}). Nada foi removido, " \
        "e o banco continua servindo à versão anterior.",
        *items.map.with_index(1) { |item, number| "#{number}. #{item}" },
        "Para atualizar, faça o que cada item pede e rode rake db:migrate de novo.\n" \
        "Para continuar usando algum dos recursos, volte o código à versão anterior.\n#{ISSUE}",
      ].join("\n\n")
    end

    # Em cada remoção. Só acusa quando a conferência de todas não barrou antes:
    # a remoção rodou isolada, ou o recurso entrou em uso entre as duas.
    def abort_if_in_use(feature)
      item = send(:"#{feature}_in_use")
      return if item.nil?

      raise [
        "A seleção de alunos usa um recurso que esta migração remove. Ela não mudou nada.", item,
        "Faça o que está acima e rode rake db:migrate de novo.\n" \
        "Para voltar à versão anterior, veja antes em rake db:migrate:status se outra remoção já rodou.\n#{ISSUE}",
      ].join("\n\n")
    end

    # A regra vale quando a condição existe e não é a de modo "Nenhuma", que o
    # sistema já tratava como fase sem a regra.
    def keep_in_phase_condition_in_use
      ids = select_values(<<~SQL.squish)
        SELECT admission_phases.id FROM admission_phases
        INNER JOIN form_conditions ON form_conditions.id = admission_phases.keep_in_phase_condition_id
        WHERE COALESCE(form_conditions.mode, '') <> 'Nenhuma'
        ORDER BY admission_phases.id
      SQL
      return if ids.empty?

      <<~MSG.strip
        "Condição de não-reprovação" da fase
           Fases que a têm: #{describe_ids(ids)}.
           Sem ela, quem não cumprir a condição de aprovação passa a ser reprovado.
           Se pode ser assim, tire-a das fases:
             UPDATE admission_phases SET keep_in_phase_condition_id = NULL;
      MSG
    end

    def candidate_can_see_flags_in_use
      phases, rankings = FLAGS.keys.map { |table| ids_with_flag_on(table) }
      return if phases.empty? && rankings.empty?

      <<~MSG.strip
        Marcas que mostram ao candidato o trabalho da comissão
           Fases com "Candidato pode ver preenchimento de ...": #{describe_ids(phases)}.
           Configurações de ranking com "Candidato pode ver posição": #{describe_ids(rankings)}.
           Sem elas, a página da inscrição deixa de mostrar pareceres, consolidação e posição.
           Se pode ser assim, desligue-as:
             UPDATE admission_phases SET candidate_can_see_member = 0, candidate_can_see_shared = 0,
               candidate_can_see_consolidation = 0;
             UPDATE ranking_configs SET candidate_can_see = 0;
      MSG
    end

    def ids_with_flag_on(table)
      on = FLAGS.fetch(table).map { |column| "#{column} = #{connection.quoted_true}" }.join(" OR ")
      select_values("SELECT id FROM #{table} WHERE #{on} ORDER BY id")
    end

    # A fase usa o recurso quando o modelo de formulário escolhido existe.
    def candidate_form_in_use
      phases = select_values(<<~SQL.squish)
        SELECT admission_phases.id FROM admission_phases
        INNER JOIN form_templates ON form_templates.id = admission_phases.candidate_form_id
        ORDER BY admission_phases.id
      SQL
      sent = select_values(<<~SQL.squish)
        SELECT admission_phase_results.id FROM admission_phase_results
        INNER JOIN filled_forms ON filled_forms.id = admission_phase_results.filled_form_id
        WHERE admission_phase_results.mode = '#{CANDIDATE_MODE}' AND filled_forms.is_filled = #{connection.quoted_true}
        ORDER BY admission_phase_results.id
      SQL
      unsent = results_with_unsent_answers
      return if phases.empty? && sent.empty? && unsent.empty?

      <<~MSG.strip
        Segundo formulário preenchido pelo candidato numa fase
           Fases com "Formulário de candidato" escolhido: #{describe_ids(phases)}.
           Formulários que o candidato enviou (admission_phase_results): #{describe_ids(sent)}.
           Formulários não enviados, mas com resposta ou arquivo gravado: #{describe_ids(unsent)}.
           Se a seleção pode ficar sem ele, tire-o das fases:
             UPDATE admission_phases SET candidate_form_id = NULL;
           Resposta gravada deixaria de aparecer no sistema, e nenhuma tela a apaga: guarde-a pelo relatório
           completo do edital, na versão anterior, e escreva na issue abaixo antes de atualizar.
      MSG
    end

    # A linha de campo sem resposta também é gravada: a caixa única com "0", a
    # lista vazia, e a cidade e o endereço só com os separadores.
    def results_with_unsent_answers
      rows = select_rows(<<~SQL.squish)
        SELECT admission_phase_results.id, form_fields.field_type, filled_form_fields.value,
          filled_form_fields.list, filled_form_fields.file,
          (SELECT COUNT(*) FROM filled_form_field_scholarities
            WHERE filled_form_field_scholarities.filled_form_field_id = filled_form_fields.id)
        FROM admission_phase_results
        INNER JOIN filled_forms ON filled_forms.id = admission_phase_results.filled_form_id
        INNER JOIN filled_form_fields ON filled_form_fields.filled_form_id = filled_forms.id
        LEFT JOIN form_fields ON form_fields.id = filled_form_fields.form_field_id
        WHERE admission_phase_results.mode = '#{CANDIDATE_MODE}' AND filled_forms.is_filled = #{connection.quoted_false}
        ORDER BY admission_phase_results.id
      SQL
      rows.filter_map do |id, type, value, list, file, scholarities|
        unchecked = type == "Checkbox Único" && value == "0"
        typed = value.to_s.gsub("<$>", "").present? && !unchecked
        id if typed || file.present? || scholarities.to_i > 0 || marked?(list)
      end.uniq
    end

    # Se a lista, guardada em YAML, tem opção marcada. A que não se lê conta.
    def marked?(list)
      Array(YAML.safe_load(list.to_s)).any?(&:present?)
    rescue Psych::Exception
      true
    end

    def require_session_in_use
      ids = select_values(<<~SQL.squish)
        SELECT id FROM admission_processes WHERE require_session = #{connection.quoted_false} ORDER BY id
      SQL
      return if ids.empty?

      <<~MSG.strip
        Inscrição sem o código por e-mail
           Editais com "Fluxo com sessão" desmarcado, abertos ou encerrados: #{describe_ids(ids)}.
           Para abrir a inscrição, também a já enviada, o candidato passa a informar o e-mail e o código que
           recebeu; o link sozinho deixa de bastar.
           Se pode ser assim, ligue a marca:
             UPDATE admission_processes SET require_session = 1;
      MSG
    end

    def sql_options_in_use
      ids = form_fields_with(SQL_KEYS).filter_map do |id, type, configuration|
        lists = type == "Campo de Aluno" ? STUDENT_SQL_LISTS[configuration["field"]] : SQL_LISTS[type]
        keys = Array(lists).flat_map { |list| ["#{list}_use_sql", "#{list}_sql"] }
        id if configuration.values_at(*keys).any?(&:present?)
      end
      return if ids.empty?

      <<~MSG.strip
        Opções de campo do formulário vindas de consulta SQL
           Campos com a consulta, ligada ou só escrita (form_fields): #{describe_ids(ids)}.
           As opções passam a ser sempre as digitadas na configuração do campo.
           Na versão anterior, na configuração desses campos, apague o texto da consulta, desmarque
           "Popular ... com SQL" e digite as opções. Se a consulta devolve duas colunas, a primeira é o que o
           candidato vê e a segunda é o que fica gravado: digite a segunda, ou as respostas já dadas deixam
           de aparecer.
      MSG
    end

    # A marca sem texto só muda como dois tipos abrem: a caixa única, marcada, e
    # a seleção não obrigatória, em branco, e não na primeira opção.
    def default_and_placeholder_in_use
      ids = form_fields_with(DEFAULT_KEYS).filter_map do |id, type, configuration|
        opens_marked = type == "Checkbox Único" || (type == "Seleção" && configuration["required"].blank?)
        id if configuration.values_at(*DEFAULT_CONTENT[type]).any?(&:present?) ||
          (opens_marked && configuration["default_check"].present?)
      end
      return if ids.empty?

      <<~MSG.strip
        "Valor padrão", "Opções selecionadas por padrão" e "Placeholder" dos campos do formulário
           Campos que os têm (form_fields): #{describe_ids(ids)}.
           Nenhum campo abre mais já respondido nem com texto de exemplo na caixa.
           Na versão anterior, na configuração desses campos, apague os textos (o da Seleção e o do Radio só
           aparecem com a marca ligada), desligue a marca e esvazie as opções selecionadas por padrão. Antes:
           - a instrução ao candidato cabe na descrição do campo;
           - a opção que só existe entre as selecionadas por padrão tem de entrar em "Opções", ou some das
             respostas já dadas;
           - a Seleção não obrigatória passa a abrir na primeira opção: se abria em branco, ponha no alto da
             lista uma opção como "Não informado", ou torne o campo obrigatório.
      MSG
    end

    # [id, tipo, configuração] dos campos que têm alguma das chaves. A
    # configuração que não é um conjunto de chaves não tem o que conferir.
    def form_fields_with(keys)
      mentions = keys.map { |key| "configuration LIKE '%#{key}%'" }.join(" OR ")
      select_rows("SELECT id, field_type, configuration FROM form_fields WHERE #{mentions} ORDER BY id").filter_map do |id, type, text|
        configuration = JSON.parse(text)
        [id.to_i, type, configuration] if configuration.is_a?(Hash) && configuration.keys.intersect?(keys)
      rescue JSON::ParserError
        nil
      end
    end

    # Tira as chaves que restaram sem efeito: vazias, ou de quando o campo era
    # de outro tipo.
    def remove_from_configurations(keys)
      form_fields_with(keys).each do |id, _, configuration|
        execute("UPDATE form_fields SET configuration = #{connection.quote(JSON.dump(configuration.except(*keys)))} WHERE id = #{id}")
      end
    end

    def describe_ids(ids)
      ids.empty? ? "0" : "#{ids.size} (id #{ids.join(", ")})"
    end
end
