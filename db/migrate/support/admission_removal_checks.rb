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
        "A seleção de alunos usa recursos que esta versão remove (#{items.size}). Nenhum deles foi removido ainda.",
        *items.map.with_index(1) { |item, number| "#{number}. #{item}" },
        "Para atualizar, faça o que cada item pede e rode rake db:migrate de novo. Os comandos, quando há, valem na\n" \
        "hora, também para a versão que está no ar, e só mudam as linhas listadas: anote antes o que o SELECT mostra.\n" \
        "Para continuar usando algum dos recursos, volte o código à versão imediatamente anterior a esta, que\n" \
        "funciona com o banco como ele está.\n#{ISSUE}",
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

    # Um item da mensagem: o recurso e, recuados, as frases e os comandos.
    def item(title, *lines)
      [title, *lines.flatten.compact.flat_map { |line| line.split("\n") }.map { |line| "   #{line}" }].join("\n")
    end

    # O comando que mostra as linhas listadas e o que as muda, e só a elas. A
    # versão anterior continua no ar entre a mensagem e o comando: se o que mudar
    # nesse meio tempo importa, a condição vai no próprio comando (unless_changed).
    def show_and_update(table, ids, columns, assignments, unless_changed: nil)
      where = "WHERE id IN (#{ids.join(", ")})"
      "  SELECT id, name, #{columns.join(", ")} FROM #{table} #{where};\n" \
      "  UPDATE #{table} SET #{assignments} #{where}#{unless_changed};"
    end

    # A coluna que não existe mais é a de um recurso já removido.
    def column_left?(table, column)
      connection.column_exists?(table, column)
    end

    # A regra vale quando a condição existe e não é a de modo "Nenhuma", que o
    # sistema já tratava como fase sem a regra.
    def keep_in_phase_condition_in_use
      return unless column_left?(:admission_phases, :keep_in_phase_condition_id)

      ids = select_values(<<~SQL.squish)
        SELECT admission_phases.id FROM admission_phases
        INNER JOIN form_conditions ON form_conditions.id = admission_phases.keep_in_phase_condition_id
        WHERE COALESCE(form_conditions.mode, '') <> 'Nenhuma'
        ORDER BY admission_phases.id
      SQL
      return if ids.empty?

      item(
        '"Condição de não-reprovação" da fase',
        "Fases que a têm: #{describe_ids(ids)}; em edital em andamento: #{describe_ids(phases_in_progress(ids))}.",
        IN_PROGRESS,
        "Sem ela, quem não cumprir a condição de aprovação passa a ser reprovado.",
        "Se pode ser assim, tire-a das fases:",
        show_and_update(:admission_phases, ids, %w[keep_in_phase_condition_id], "keep_in_phase_condition_id = NULL")
      )
    end

    def candidate_can_see_flags_in_use
      phases, rankings = FLAGS.keys.map { |table| ids_with_flag_on(table) }
      return if phases.empty? && rankings.empty?

      item(
        "Marcas que mostram ao candidato o trabalho da comissão",
        "Fases com \"Candidato pode ver preenchimento de ...\": #{describe_ids(phases)}; " \
        "em edital em andamento: #{describe_ids(phases_in_progress(phases))}.",
        "Configurações de ranking com \"Candidato pode ver posição\": #{describe_ids(rankings)}; " \
        "em edital em andamento: #{describe_ids(rankings_in_progress(rankings))}.",
        IN_PROGRESS,
        "Sem elas, a página da inscrição deixa de mostrar pareceres, consolidação e posição.",
        "Se pode ser assim, desligue-as:",
        { admission_phases: phases, ranking_configs: rankings }.filter_map { |table, ids|
          columns = flags_left(table)
          show_and_update(table, ids, columns, columns.map { |column| "#{column} = 0" }.join(", ")) if ids.any?
        }
      )
    end

    def flags_left(table)
      FLAGS.fetch(table).select { |column| column_left?(table, column) }
    end

    def ids_with_flag_on(table)
      flags = flags_left(table)
      return [] if flags.empty?

      on = flags.map { |column| "#{column} = #{connection.quoted_true}" }.join(" OR ")
      select_values("SELECT id FROM #{table} WHERE #{on} ORDER BY id")
    end

    IN_PROGRESS = "(Em andamento: no prazo de inscrição ou edição, ou com candidatura enviada ainda sem decisão.)"
    private_constant :IN_PROGRESS

    # O edital em que mudar a fase ou o ranking alcança alguém: depois do prazo,
    # enquanto houver candidatura enviada sem decisão, em qualquer fase.
    def processes_in_progress
      <<~SQL.squish
        #{open_processes} OR id IN (
          SELECT a.admission_process_id FROM admission_applications a
          INNER JOIN filled_forms ff ON ff.id = a.filled_form_id AND ff.is_filled = #{connection.quoted_true}
          WHERE COALESCE(a.status, '') NOT IN ('Aprovado', 'Reprovado', 'Cancelado'))
      SQL
    end

    # O edital com a inscrição ou a edição no prazo.
    def open_processes
      today = connection.quote(Date.current)
      "SELECT id FROM admission_processes WHERE (start_date <= #{today} AND (end_date >= #{today} OR edit_date >= #{today}))"
    end

    def phases_in_progress(ids)
      return [] if ids.empty?

      select_values(<<~SQL.squish)
        SELECT DISTINCT admission_phase_id FROM admission_process_phases
        WHERE admission_phase_id IN (#{ids.join(", ")}) AND admission_process_id IN (#{processes_in_progress})
        ORDER BY admission_phase_id
      SQL
    end

    def rankings_in_progress(ids)
      return [] if ids.empty?

      select_values(<<~SQL.squish)
        SELECT DISTINCT ranking_config_id FROM admission_process_rankings
        WHERE ranking_config_id IN (#{ids.join(", ")}) AND admission_process_id IN (#{processes_in_progress})
        ORDER BY ranking_config_id
      SQL
    end

    # A fase usa o recurso quando o modelo de formulário escolhido existe.
    def candidate_form_in_use
      return unless column_left?(:admission_phases, :candidate_form_id)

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

      item(
        "Segundo formulário preenchido pelo candidato numa fase",
        "Fases com \"Formulário de candidato\" escolhido: #{describe_ids(phases)}; " \
        "em edital em andamento: #{describe_ids(phases_in_progress(phases))}.",
        IN_PROGRESS,
        "Formulários que o candidato enviou (admission_phase_results): #{describe_ids(sent)}.",
        "Formulários não enviados, mas com resposta ou arquivo gravado: #{describe_ids(unsent)}.",
        "Se a seleção pode ficar sem ele, siga esta ordem: sem o formulário na fase, o relatório perde as respostas.",
        (KEEP_SENT_ANSWERS if sent.any?), (keep_unsent_answers(unsent) if unsent.any?),
        (["- Só depois de guardar as respostas, tire o formulário das fases. O comando não mexe na fase que tem",
          "  resposta enviada, para o relatório continuar a trazê-la:",
          show_and_update(:admission_phases, phases, %w[candidate_form_id], "candidate_form_id = NULL",
            unless_changed: WITHOUT_SENT_ANSWERS)] if phases.any?)
      )
    end

    WITHOUT_SENT_ANSWERS = <<~SQL.chomp
      \n    AND id NOT IN (SELECT r.admission_phase_id FROM admission_phase_results r
            INNER JOIN filled_forms ff ON ff.id = r.filled_form_id
            WHERE r.mode = '#{CANDIDATE_MODE}' AND ff.is_filled = 1 AND r.admission_phase_id IS NOT NULL)
    SQL
    private_constant :WITHOUT_SENT_ANSWERS

    KEEP_SENT_ANSWERS = <<~MSG
      - Guarde as respostas enviadas, na versão anterior, pelo relatório completo do edital. Elas impedem a
        atualização e nenhuma tela as apaga: com elas guardadas, escreva na issue abaixo.
    MSG
    private_constant :KEEP_SENT_ANSWERS

    # A resposta não enviada não sai em relatório nenhum. O valor padrão gravado
    # entra aqui porque a linha não diz de onde o valor veio: quem apaga é a
    # pessoa, depois de ver. O registro é o mesmo antes e depois do envio, e por
    # isso os comandos conferem de novo se ele continua não enviado.
    def keep_unsent_answers(ids)
      unsent = "SELECT r.filled_form_id FROM admission_phase_results r\n" \
        "      INNER JOIN filled_forms ff ON ff.id = r.filled_form_id\n" \
        "      WHERE r.id IN (#{ids.join(", ")}) AND ff.is_filled = 0"
      <<~MSG
        - As respostas não enviadas não saem em relatório. Esta consulta as mostra, para guardar as que
          interessarem (o arquivo se abre em /files/ seguido do que está em file):
          SELECT r.id, ff.is_filled AS enviado, a.id AS candidatura, a.name, p.name AS fase, c.name AS campo, f.value, f.list, f.file,
            s.level, s.institution, s.course
            FROM admission_phase_results r
            INNER JOIN filled_forms ff ON ff.id = r.filled_form_id
            INNER JOIN filled_form_fields f ON f.filled_form_id = r.filled_form_id
            LEFT JOIN admission_applications a ON a.id = r.admission_application_id
            LEFT JOIN admission_phases p ON p.id = r.admission_phase_id
            LEFT JOIN form_fields c ON c.id = f.form_field_id
            LEFT JOIN filled_form_field_scholarities s ON s.filled_form_field_id = f.id
            WHERE r.id IN (#{ids.join(", ")}) ORDER BY r.id, f.id;
          Pode haver ali só o valor padrão de um campo, gravado quando a equipe salvou a candidatura, sem que o
          candidato o tenha visto. O que não interessa guardar, ou já foi guardado, se apaga assim. A que o
          candidato tiver enviado depois desta mensagem (enviado = 1) fica, e a próxima conferência a acusa:
          DELETE FROM filled_form_field_scholarities WHERE filled_form_field_id IN (SELECT id FROM filled_form_fields
            WHERE filled_form_id IN (#{unsent}));
          UPDATE filled_form_fields SET value = NULL, list = NULL, file = NULL
            WHERE filled_form_id IN (#{unsent});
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
      return unless column_left?(:admission_processes, :require_session)

      ids = select_values(<<~SQL.squish)
        SELECT id FROM admission_processes WHERE require_session = #{connection.quoted_false} ORDER BY id
      SQL
      return if ids.empty?

      open = select_values("#{open_processes} AND id IN (#{ids.join(", ")}) ORDER BY id")
      item(
        "Inscrição sem o código por e-mail",
        "Editais com \"Fluxo com sessão\" desmarcado: #{describe_ids(ids)}; abertos hoje: #{describe_ids(open)}.",
        "Para abrir a inscrição, também a já enviada, o candidato passa a informar o e-mail e o código que",
        "recebeu; o link sozinho deixa de bastar.",
        "Se pode ser assim, ligue a marca:",
        show_and_update(:admission_processes, ids, %w[require_session], "require_session = 1")
      )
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
           - a Seleção não obrigatória passa a abrir na primeira opção, também no formulário em que a resposta
             já gravada está em branco: quem o reabrir e salvar sem mexer nela grava essa opção. Se o campo abria
             em branco, ponha no alto da lista uma opção como "Não informado", ou torne-o obrigatório.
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
