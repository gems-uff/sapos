# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Main helpers of the application
module ApplicationHelper
  include NumbersHelper

  def optional_navigation(options)
    render_navigation(options)
  rescue NoMethodError
    ""
  end

  def display_none_if_logged_out
    'style="display:none;"'.html_safe unless user_signed_in?
  end

  def signed_in_class
    @show_background ? "signed-in" : "signed-out"
  end

  def rescue_blank_text(texts = nil, options = {})
    options[:blank_text] ||= I18n.t("rescue_blank_text")
    options[:method_call] ||= :to_s
    options[:separator] ||= ", "
    texts = [texts] unless texts.kind_of?(Array)

    result = texts.keep_if { |text| not text.blank? }
      .collect { |text| text.send(options[:method_call]) }

    return options[:blank_text] if result.empty?
    result.join(options[:separator])
  end

  # Texto que entra em célula ou pdf.text com inline_format. O Prawn lê a
  # marcação do texto inteiro, e só quem escreve o código ou o template marca:
  # o valor que veio de um campo é escapado e sai no PDF como foi digitado. Sem
  # isso ele muda a aparência, põe link no documento ou derruba o PDF (fonte que
  # não existe). Array é escapado item a item; número, data e nil passam como
  # estão. É o mesmo escape dos dados que preenchem um template.
  def pdf_escape(value)
    case value
    when String then CodeEvaluator::ESCAPES[:pdf].call(value)
    when Array then value.map { |item| pdf_escape(item) }
    else value
    end
  end

  def monthyear2(date, options = {})
    options[:blank_text] ||= I18n.t("rescue_blank_text")
    return options[:blank_text] if date.nil?
    I18n.localize(date, format: :monthyear2)
  end

  # Formata uma data no padrao brasileiro (%d/%m/%Y).
  #
  # A conversao para Date e deliberada, nao defensiva: o I18n escolhe o formato
  # pela classe do argumento, e time.formats.default e o formato longo por
  # extenso ("sabado, 08 de agosto de 2026, 14:30 h"). Sem o to_date, uma coluna
  # datetime sairia nesse formato em vez de 08/08/2026.
  #
  # A fonte do formato e sempre o arquivo de locale (config/locales/
  # datetime.pt-BR.yml). Nao use to_fs(:default) no codigo da aplicacao: ele le
  # de Date::DATE_FORMATS, em config/initializers/datetime.rb, que e outra fonte
  # -- e as duas ja divergem para Time.
  def date_br(date, options = {})
    options[:blank_text] ||= I18n.t("rescue_blank_text")
    return options[:blank_text] if date.nil?
    I18n.localize(date.to_date, format: :default)
  end

  def read_attribute(record, attribute_name)
    return nil unless record.respond_to?(attribute_name)

    record.send(attribute_name)
  end

  def city_widget(record, options, attributes = {})
    render(partial: "application/city_widget", locals: {
      record: record,
      options: options,
      attributes: attributes
    })
  end

  def identity_issuing_place_widget(record, options, attributes = {})
    render(partial: "application/identity_issuing_place_widget", locals: {
      record: record,
      options: options,
      attributes: attributes,
    })
  end

  def form_field_name_widget(record, options, attributes = {})
    render(partial: "application/form_field_name_widget", locals: {
      options: options,
      attributes: attributes,
    })
  end

  def month_year_widget(record, options, attribute, extra = {})
    config = ActiveScaffold::Config::Core.new(record.class)
    extra[:date_options] ||= {}
    extra[:select_options] ||= {}
    extra[:required] ||= extra[:required].nil? ?
      config.columns[attribute].required? :
      extra[:required]
    extra[:multiparameter] ||= extra[:multiparameter].nil? ||
      extra[:multiparameter]
    extra[:force_send] ||= extra[:force_send].nil? ? false : extra[:force_send]
    year_range = CustomVariable.month_year_range
    start_year = Time.current.year - year_range[0]
    end_year = Time.current.year + year_range[1]
    start_year, end_year = end_year, start_year if year_range[2]
    date_options = {
      discard_day: true,
      start_year: start_year,
      end_year: end_year
    }.merge(extra[:date_options])
    unless extra[:required]
      date_options[:include_blank] = true
      date_options[:default] = nil
    end
    render(partial: "application/month_year_widget",
           locals: { record: record,
                     options: options,
                     date_options: options.merge(date_options),
                     attribute: attribute,
                     extra: extra })
  end

  def code_mirror_text_area_widget(column, id, type, options, set_size = false, line_wrapping = false, local = "", **extra_data)
    if set_size && set_size.is_a?(TrueClass)
      set_size_str = "'#{options[:value].count("\n") + 2}em'"
    elsif set_size
      set_size_str = "'#{set_size}em'"
    else
      set_size_str = "null"
    end

    block = text_area(:record, :sql_query, options)
    block + "<script>
    (function(){
      const mode = #{local.to_json};
      switch(mode) {
        case 'assertions':
          createPDFCodeMirror('#{id}', '#{type}', #{line_wrapping ? "true" : "false"}, #{set_size_str}, #{extra_data.to_json});
          break;
        case 'notifications':
          createEmailCodeMirror('#{id}', '#{type}', #{line_wrapping ? "true" : "false"}, #{set_size_str}, #{extra_data.to_json});
          break;
        default:
          createCodeMirror('#{id}', '#{type}', #{line_wrapping ? "true" : "false"}, #{set_size_str});
      }
    })();
    </script>".html_safe
  end

  def code_mirror_view_widget(id, type, value, set_size = false, line_wrapping = false)
    set_size_str = set_size ?
      ".setSize(null, '#{(set_size.is_a?(TrueClass) ? value.count("\n") + 2 : set_size)}em')" :
      ""
    "<div id='#{id}'></div>
    <script>
    CodeMirror(document.getElementById('#{id}'),
     {mode: '#{type}',
      value: '#{escape_javascript(value)}',
      indentWithTabs: true,
      smartIndent: true,
      lineNumbers: true,
      matchBrackets : true,
      autofocus: true,
      readOnly: true,
      lineWrapping: #{line_wrapping ? "true" : "false"}
     }
    )#{set_size_str};
    </script>".html_safe
  end

  def active_scaffold_input_carrierwave_fix(column, options)
    # Based on https://github.com/activescaffold/active_scaffold/blob/master/lib/active_scaffold/bridges/carrierwave/form_ui.rb
    record = options[:object]
    carrierwave = record.send(column.name.to_s)
    return carrierwave_marked_for_removal(column, options, carrierwave) if record.send("remove_#{column.name}?") && carrierwave.file.present?
    content = get_column_value(record, column) if carrierwave.file.present?
    active_scaffold_file_with_content(column, options, content, "remove_", "carrierwave_controls") do
      cache_field_options = {
      name: options[:name].gsub(/\[#{column.name}\]$/, "[#{column.name}_cache]"),
      id: options[:id] + "_cache",
      # Change >
      object: record
        # < Change
      }
      hidden_field(:record, "#{column.name}_cache", cache_field_options)
    end
  end

  # O campo cujo arquivo gravado a pessoa ja mandou remover, num envio recusado
  # (AdmissionApplication#refill_form): igual ao que o clique em "Remover
  # arquivo" deixa na pagina (active_scaffold.js), com o arquivo escondido, a
  # marca feita e a escolha de outro a vista. A gem so desenha o campo sem a
  # marca.
  def carrierwave_marked_for_removal(column, options, carrierwave)
    options = active_scaffold_input_text_options(options.merge(column.options))
    required = options.delete(:required)
    content_tag(:div, class: "carrierwave_controls file-input-controls", data: { required: }) do
      concat(content_tag(:div, style: "display: none") do
        concat link_to(carrierwave.file.filename, download_url(carrierwave.medium_hash))
        concat " | "
        concat hidden_field_tag(options[:name].sub(/\[#{column.name}\]\z/, "[remove_#{column.name}]"), "true", id: nil, class: "remove_file")
        concat link_to(as_(:remove_file), "#", class: "remove-file-btn")
      end)
      concat file_field(:record, column.name, options)
    end
  end

  def toggable_area(
    title, title_tag: :h5, enabled: true, visible: true, id: nil,
    group_tag: :div, group_options: {}, &block
  )
    id ||= "group_#{SecureRandom.random_number(1_000_000)}"
    return tag.div(id:, &block) if !enabled
    style = visible ? "" : "display:none;"
    title_part = tag.send(title_tag) do
      concat title.to_s
      concat " "
      concat content_tag(:a, (visible ? "Ocultar" : "Mostrar"),
        href: "#", class: "as-js-button visibility-toggle",
        "data-toggable" => id,
        "data-show" => "Mostrar",
        "data-hide" => "Ocultar"
      )
    end
    body_part = content_tag(group_tag, **group_options.merge(id:, style:), &block)
    title_part + body_part
  end

  # Linhas do subformulário pela ordem e, na mesma ordem, pelo id. A gravada sem
  # ordem vai para o começo, onde o order(:order, :id) do banco a põe. A nova, que
  # volta sem id no formulário recusado, fica depois das gravadas de mesma ordem
  # e, sem ordem, no fim. O índice desempata: o sort_by não guarda a sequência.
  def sort_subform_rows(rows)
    last = Float::INFINITY
    rows.each_with_index.sort_by do |row, index|
      [row.order || (row.id ? -last : last), row.id || last, index]
    end.map(&:first)
  end

  def role_selector(current_user)
    unless current_user.blank? || current_user.roles.length < 2
      form_with url: change_role_path, method: :post, local: true do
        select_tag(:role_id,
                    options_from_collection_for_select(
                      UserRole.where(user: current_user).includes(:role).map(&:role),
                      :id,
                      :name,
                      current_user.actual_role
                    ), { onchange: "this.form.submit();" }
        )
      end
    end
  end
end
