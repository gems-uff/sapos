# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# O que a pessoa digitou numa gravacao da candidatura recusada por inteiro, e
# que a pagina que volta nao devolve nos campos (AdmissionApplication#refill_form
# devolve os dos formularios abertos). A pagina o mostra junto do motivo, como
# texto para copiar (admissions/filled_form/_refused_submission).
#
# So le, e so mostra valor que veio no proprio envio. O nome do formulario e o
# rotulo do campo saem apenas do que a pessoa ve: o formulario que a pagina
# mostra a ela (shown) ou, na tela interna, o que o Ability a deixa ler
# (reader). Do resto volta o texto enviado, sem dizer de onde e, sem comparar
# com o que esta gravado e igual exista ou nao o formulario: a resposta nao
# revela nada dele.
class Admissions::RefusedSubmission
  # Um formulario com o que foi digitado nele: fields sao pares [rotulo, texto].
  Form = Struct.new(:name, :fields)

  SCHOLARITY_ATTRIBUTES = %i[level status institution course location grade grade_interval start_date end_date].freeze

  # forms: os formularios que nao voltaram preenchidos (Form). unnamed: os
  # textos sem rotulo. files: os campos de arquivo dos formularios que voltaram
  # preenchidos, a escolher de novo.
  attr_reader :forms, :unnamed, :files

  # application: a candidatura; as leituras usam uma copia dela, para nao pegar
  # o que a pagina ja pos em memoria. params: os parametros permitidos do envio.
  # refilled: se refill_form devolveu os formularios abertos. shown: se a pagina
  # mostra os formularios da candidatura. reader: o Ability de quem envia, na
  # tela interna. permissions: as mesmas de prepare_application_forms.
  def initialize(application, params, refilled:, shown:, reader: nil, **permissions)
    @application = Admissions::AdmissionApplication.find(application.id)
    @params = self.class.plain(params.to_h.with_indifferent_access)
    @refilled = refilled
    @shown = shown
    @reader = reader
    @permissions = permissions
    @forms = []
    @unnamed = []
    @files = []
    collect_main_form
    collect_letter_requests
    collect_phase_forms
    collect_rankings
  end

  def any?
    [forms, unnamed, files].any?(&:present?)
  end

  # Os parametros so com texto, colecoes e o envio de arquivo dos campos: o que
  # mais o formulario aceitar como valor solto nao e coisa digitada.
  def self.plain(value, key = nil)
    case value
    when Hash then value.to_h { |name, item| [name, plain(item, name)] }.compact.with_indifferent_access
    when Array then key.to_s == "filled_form_attributes" ? nil : value.filter_map { |item| plain(item) }
    when String then value
    when Numeric, true, false then value.to_s
    else key.to_s == "file" && value.respond_to?(:original_filename) ? { filename: value.original_filename.to_s, uploaded: true }.with_indifferent_access : nil
    end
  end

  private
    def collect_main_form
      name = Admissions::AdmissionApplication.model_name.human
      filled_form = @application.filled_form
      attributes = @params[:filled_form_attributes]
      if refilled_main?
        collect_files(name, filled_form, attributes)
      elsif @shown || reads?(filled_form)
        add_form(name, attribute_changes(@application, @params, %i[name email]) +
          field_changes(filled_form, attributes, @application))
      else
        add_unnamed([@params.values_at(:name, :email), texts(attributes)])
      end
    end

    # Os campos do pedido de carta tem rotulo fixo, e nao do modelo de
    # formulario. O pedido novo que quem edita nao acrescenta nao voltou, nem o
    # formulario da carta de pedido novo (refill_form). O nome gravado do
    # recomendador so vai no titulo quando a pagina tambem o mostra.
    def collect_letter_requests
      entries(@params[:letter_requests_attributes]).each do |entry|
        next if ActiveModel::Type::Boolean.new.cast(entry[:_destroy])

        letter = @application.letter_requests.find { |request| request.id.to_s == entry[:id].to_s }
        letter = nil unless letter && (@shown || reads?(letter))
        name = letter && @shown ? I18n.t("admissions.refused_submission.letter", name: letter.name) :
          Admissions::LetterRequest.model_name.human
        unless refilled_main? && (letter || adds_letters?)
          add_form(name, attribute_changes(letter || Admissions::LetterRequest.new, entry, %i[name email telephone]))
        end
        if letter.nil?
          add_unnamed(texts(entry[:filled_form_attributes]))
        else
          open = refilled_main? && (@permissions[:can_edit_override] || letter.answered?)
          collect_form(name, letter.filled_form, entry[:filled_form_attributes], letter, open:)
        end
      end
    end

    def collect_phase_forms
      phase_forms = @application.phase_forms(**@permissions)
      %i[results evaluations].each do |field|
        entries(@params[:"#{field}_attributes"]).each do |entry|
          phase_form = phase_forms.find do |candidate|
            candidate[:field] == field && @application.phase_form_entry?(entry, candidate)
          end
          object = phase_form[:object] if phase_form && (@shown || reads_phase_form?(phase_form[:object]))
          object ||= read_elsewhere(field, entry)
          next add_unnamed(texts(entry[:filled_form_attributes])) if object.nil?

          collect_form(phase_form_name(object), object.filled_form, entry[:filled_form_attributes], nil,
            open: @refilled && phase_form.present? && phase_form[:can_edit_form])
        end
      end
    end

    # A pagina le os rankings do banco a cada vez (ordered_rankings): o que foi
    # digitado neles nunca volta no campo.
    def collect_rankings
      entries(@params[:rankings_attributes]).each do |entry|
        ranking = @application.rankings.find { |result| result.id.to_s == entry[:id].to_s }
        if ranking && ((@shown && ranking.filled_form.is_filled) || reads?(ranking))
          collect_form(ranking.ranking_config.name, ranking.filled_form, entry[:filled_form_attributes], nil, open: false)
        else
          add_unnamed(texts(entry[:filled_form_attributes]))
        end
      end
    end

    def refilled_main?
      @refilled && @application.can_edit_main_form?(**@permissions.except(:committee_permission_user))
    end

    # Se quem edita acrescenta pedido de carta.
    def adds_letters?
      @permissions[:can_edit_override] || @permissions[:check_candidate_permission]
    end

    # O formulario de fase que a pagina nao mostra, em geral porque a
    # candidatura voltou de fase, mas que a tela interna deixa a pessoa ler de
    # outro jeito: o ja gravado, pelo Ability (o parecer de outro membro, so na
    # edicao total), e o que ainda nao existe, para quem le os modelos de
    # formulario.
    def read_elsewhere(field, entry)
      return if @reader.nil?

      member = entry[:user_id].to_s
      found = @application.public_send(field).find { |object| object.persisted? && @application.phase_form_entry?(entry, { field:, object: }) }
      if found
        own = field == :results || @permissions[:can_edit_override] || found.user_id == @permissions[:committee_permission_user]&.id
        return found if own && reads?(found)
        return
      end
      return if entry[:id].present? || !@permissions[:can_edit_override]

      phase = @application.admission_process.phases.find { |link| link.admission_phase_id.to_s == entry[:admission_phase_id].to_s }&.admission_phase
      return if phase.nil?

      if field == :evaluations
        return if phase.member_form.nil? || phase.admission_committees.none? { |committee| committee.users.any? { |user| user.id.to_s == member } }
        object = Admissions::AdmissionPhaseEvaluation.new(admission_phase: phase, user_id: member)
      else
        template = { Admissions::AdmissionPhaseResult::SHARED => phase.shared_form,
                     Admissions::AdmissionPhaseResult::CANDIDATE => phase.candidate_form }[entry[:mode]]
        return if template.nil?
        object = Admissions::AdmissionPhaseResult.new(admission_phase: phase, mode: entry[:mode])
      end
      object if reads?(object.filled_form.form_template)
    end

    def reads?(object)
      @reader.present? && @reader.can?(:read, object)
    end

    # O formulario de fase percorrida, com a edicao fechada para a pessoa. O que
    # ainda nao foi gravado nao tem registro que o Ability diga se ela le: vale
    # o parecer dela, que a pendencia pede, o da comissao da fase, e quem le os
    # modelos de formulario.
    def reads_phase_form?(object)
      return reads?(object) if object.persisted?
      return true if reads?(object.filled_form.form_template)

      user = @permissions[:committee_permission_user]
      return object.user_id == user&.id if object.is_a?(Admissions::AdmissionPhaseEvaluation)
      object.admission_phase.committee_users_for_candidate(@application).key?(user&.id)
    end

    # O mesmo nome que a pagina da ao formulario (_candidate_forms).
    def phase_form_name(object)
      kind = object.respond_to?(:mode) ? object.mode : object.user&.name
      "#{object.admission_phase.name} (#{kind})"
    end

    def collect_form(name, filled_form, attributes, owner, open:)
      if open
        collect_files(name, filled_form, attributes)
      else
        add_form(name, field_changes(filled_form, attributes, owner))
      end
    end

    def add_form(name, fields)
      forms << Form.new(name, fields) if fields.present?
    end

    def add_unnamed(values)
      unnamed.concat([values].flatten.select(&:present?))
    end

    def entries(attributes)
      Admissions::FilledForm.nested_entries(attributes)
    end

    # As linhas de campo enviadas, em pares [campo do modelo, entrada]. A linha
    # que nao e do formulario vem sem o campo.
    def submitted_fields(filled_form, attributes)
      return [] unless attributes.is_a?(Hash)

      form_fields = filled_form.form_template.fields.index_by { |form_field| form_field.id.to_s }
      stored = filled_form.fields.select(&:persisted?).to_h { |field| [field.id.to_s, field.form_field_id.to_s] }
      entries(attributes[:fields_attributes]).map do |entry|
        [form_fields[entry[:id].present? ? stored[entry[:id].to_s] : entry[:form_field_id].to_s], entry]
      end
    end

    def collect_files(name, filled_form, attributes)
      submitted_fields(filled_form, attributes).each do |form_field, entry|
        next unless form_field&.is_file_field? && uploaded_name(entry)
        files << I18n.t("admissions.refused_submission.file_field", field: form_field.name, form: name)
      end
    end

    # O que foi digitado e difere do que esta gravado, em pares [rotulo, texto].
    def field_changes(filled_form, attributes, owner)
      known, unknown = submitted_fields(filled_form, attributes).partition(&:first)
      add_unnamed(unknown.map { |_, entry| field_texts(entry) })
      stored = filled_form.fields.index_by(&:form_field_id)
      known.filter_map do |form_field, entry|
        text = field_change(form_field, stored[form_field.id] || Admissions::FilledFormField.new(form_field:), entry, owner)
        [form_field.name, text] if text
      end
    end

    def attribute_changes(owner, entry, attributes)
      attributes.filter_map do |attribute|
        next if !entry.key?(attribute) || same_text?(entry[attribute], owner[attribute])
        [owner.class.human_attribute_name(attribute), entry[attribute].presence || blank_text]
      end
    end

    def field_change(form_field, stored, entry, owner)
      if form_field.is_file_field?
        file = uploaded_name(entry)
        if file
          I18n.t("admissions.refused_submission.file", name: file)
        elsif stored.file_before_type_cast.present?
          removal_text(entry)
        end
      elsif entry.key?(:scholarities_attributes)
        scholarities_change(form_field, stored, entries(entry[:scholarities_attributes]))
      elsif entry[:list].is_a?(Array)
        list = entry[:list].select(&:present?)
        options = form_field.get_values_map("default_values").merge(form_field.get_values_map("values"))
        list.map { |item| options[item] || item }.join(", ").presence || blank_text if list.sort != Array(stored.list).map(&:to_s).select(&:present?).sort
      elsif entry[:value].is_a?(String)
        synced = owner && form_field.sync.present? && owner[Admissions::FormField::SYNCS_MAP[form_field.sync]]
        value_text(form_field, entry[:value]) unless same_text?(entry[:value], synced.presence || stored.value)
      end
    end

    def value_text(form_field, value)
      case form_field.field_type
      when Admissions::FormField::SELECT, Admissions::FormField::RADIO
        form_field.get_values_map("values")[value] || value
      when Admissions::FormField::SINGLE_CHECKBOX
        I18n.t("admissions.refused_submission.#{value == "1" ? "checked" : "unchecked"}")
      else
        value
      end.then { |text| joined(text).presence || blank_text }
    end

    # A cidade e o endereco chegam com as partes juntas por este separador, que
    # vem tambem quando todas estao em branco, e a cidade da formacao, com a
    # virgula (_generic_city_field, _scholarity_item).
    def joined(value)
      return value if value.exclude?(" <$>")
      value.split("<$>").map(&:strip).select(&:present?).join(", ")
    end

    def blank_place?(value)
      value.delete(", ").empty?
    end

    # As linhas de formacao novas ou alteradas, uma por linha do texto.
    def scholarities_change(form_field, stored, rows)
      options = { level: form_field.get_values_map("values"), status: form_field.get_values_map("statuses") }
      lines = rows.filter_map do |row|
        next if ActiveModel::Type::Boolean.new.cast(row[:_destroy])

        current = stored.scholarities.find { |scholarity| scholarity.id.to_s == row[:id].to_s }
        values = SCHOLARITY_ATTRIBUTES.index_with { |attribute| row[attribute].to_s }.select { |attribute, _| row.key?(attribute) }
        values[:location] = "" if values.key?(:location) && blank_place?(values[:location])
        next if values.all? { |attribute, value| same_text?(value, current && displayed(current[attribute])) }

        values.map { |attribute, value| options.dig(attribute, value) || value }.select(&:present?).join(" - ")
      end
      lines.select(&:present?).join("\n").presence
    end

    # A data como o campo da formacao a mostra e manda (_scholarity_item).
    def displayed(value)
      value.is_a?(Date) ? I18n.l(value, format: :default) : value
    end

    def same_text?(submitted, stored)
      submitted, stored = [submitted, stored].map { |value| joined(value.to_s).gsub("\r\n", "\n") }
      submitted == stored
    end

    def blank_text
      I18n.t("admissions.refused_submission.blank")
    end

    # O pedido de remover o arquivo gravado. No formulario que voltou preenchido
    # ele volta marcado no campo (refill_form).
    def removal_text(entry)
      I18n.t("admissions.refused_submission.remove_file") if ActiveModel::Type::Boolean.new.cast(entry[:remove_file])
    end

    # O nome do arquivo enviado, por escolha ou pela camera. A camera aberta
    # sem foto tirada manda o conteudo vazio.
    def uploaded_name(entry)
      file = entry[:file]
      return unless file.is_a?(Hash)
      file[:filename].to_s if file[:uploaded] || file[:base64_contents].present?
    end

    # Os textos de um formulario que a pessoa nao ve.
    def texts(attributes)
      return [] unless attributes.is_a?(Hash)
      entries(attributes[:fields_attributes]).map { |entry| field_texts(entry) }
    end

    def field_texts(entry)
      [
        entry[:value], entry[:list], uploaded_name(entry), removal_text(entry),
        entries(entry[:scholarities_attributes]).map { |row| row.values_at(*SCHOLARITY_ATTRIBUTES) },
      ].flatten.grep(String).map { |value| joined(value) }.reject { |value| blank_place?(value) }
    end
end
