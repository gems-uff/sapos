# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class Admissions::FilledFormField < ActiveRecord::Base
  has_paper_trail

  serialize :list, coder: YAML

  belongs_to :filled_form, optional: false,
    class_name: "Admissions::FilledForm"
  belongs_to :form_field, optional: false,
    class_name: "Admissions::FormField"

  has_many :scholarities, dependent: :delete_all,
    class_name: "Admissions::FilledFormFieldScholarity"

  validates :filled_form, presence: true
  validates :form_field, presence: true

  mount_uploader :file, FormFileUploader

  # Extensoes aceitas em campo de arquivo que nao configura a propria lista
  # ("values"): documentos, imagens, audio, video e compactados. Fica de fora o
  # que executa no navegador ou no computador (html, svg, xml, js, exe) e o
  # PostScript, que e linguagem de programacao. O download (FilesController) ja
  # nao abre como pagina o que nao e PDF ou imagem; esta lista impede que o
  # formulario publico sirva para distribuir executavel. O limite de tamanho
  # (size_of_file) vale para todos. O campo da foto do aluno tem lista propria
  # (photo_extensions).
  DEFAULT_FILE_EXTENSIONS = %w[
    pdf doc docx odt rtf txt xls xlsx
    jpg jpeg png gif webp heic
    mp3 m4a ogg opus mp4 mov webm
    zip rar 7z tar.gz tgz
  ].freeze

  validate :that_form_field_belongs_to_the_template,
    if: -> { self.new_record? || self.form_field_id_changed? }
  validate :that_either_value_or_file_is_filled
  validate :that_value_follows_configuration_rules
  validate :size_of_file
  validate :that_new_file_goes_to_file_field

  accepts_nested_attributes_for :scholarities, reject_if: :all_blank,
    allow_destroy: true

  after_initialize :set_default_values

  def set_default_values
    return if self.form_field.nil?
    configuration = self.form_field.config_hash
    case self.form_field.field_type
    when Admissions::FormField::STRING
      self.value = configuration["default"] if self.value.nil?
    when Admissions::FormField::SELECT
      self.value = configuration["default"] if self.value.nil? &&
        self.form_field.get_values_map("values")[configuration["default"]].present?
    when Admissions::FormField::COLLECTION_CHECKBOX
      self.list = self.form_field.get_values_map("default_values").keys if
        self.list.nil?
    when Admissions::FormField::RADIO
      self.value = configuration["default"] if self.value.nil? &&
        self.form_field.get_values_map("values")[configuration["default"]].present?
    when Admissions::FormField::SINGLE_CHECKBOX
      self.value = configuration["default_check"] ? "1" : "0" if self.value.nil?
    when Admissions::FormField::TEXT, Admissions::FormField::NUMBER, Admissions::FormField::DATE
      self.value = configuration["default"] if self.value.nil?
    end
  end

  # O campo vem do formulario que o cliente submete: um form_field de outro
  # template gravaria valor que nenhuma tela oferece e que, pelo nome, tomaria
  # o lugar do campo verdadeiro em to_fields_hash.
  def that_form_field_belongs_to_the_template
    return if self.form_field.nil? || self.filled_form.nil?
    return if self.form_field.form_template_id == self.filled_form.form_template_id
    self.errors.add(:form_field, :invalid)
  end

  def that_either_value_or_file_is_filled
    presence = [self.file.present?, self.value.present?, self.list.present?]
    if presence.count { |x| x } > 1
      add_error(:multiple_filling)
    end
  end

  def that_value_follows_configuration_rules
    return if self.form_field.nil?
    configuration = self.form_field.config_hash
    case self.form_field.field_type
    when Admissions::FormField::STRING
      validate_value_required(configuration)
    when Admissions::FormField::SELECT
      validate_value_required(configuration)
    when Admissions::FormField::RADIO
      validate_value_required(configuration)
    when Admissions::FormField::COLLECTION_CHECKBOX
      validate_collection_checkbox(configuration)
    when Admissions::FormField::SINGLE_CHECKBOX
      nil
    when Admissions::FormField::FILE
      validate_file_field(configuration)
    when Admissions::FormField::TEXT
      validate_value_required(configuration)
    when Admissions::FormField::STUDENT_FIELD
      validate_student_field(configuration)
    when Admissions::FormField::CITY
      validate_city_field(configuration)
    when Admissions::FormField::RESIDENCY
      validate_residency_field(configuration)
    when Admissions::FormField::NUMBER
      validate_number_field(configuration)
    when Admissions::FormField::DATE
      validate_date_field(configuration)
    end
  end

  # Se o campo tem arquivo recebido neste envio e ainda nao gravado (em cache
  # no CarrierWave, inclusive a foto em base64). O arquivo gravado, o marcado
  # para remover e o campo sem envio nao contam.
  def unsaved_upload?
    self.file.cached?
  end

  # O formulario aceita `file` em toda linha de campo; so o campo que guarda
  # arquivo tem lista de extensoes e destino para ele. Olha so o envio novo:
  # linha antiga com arquivo em campo de texto continua editavel. O arquivo
  # fica no campo de proposito: limpa-lo aqui deixaria o registro sem mudanca,
  # e a validacao do gravar (que o autosave pula nesse caso) passaria.
  def that_new_file_goes_to_file_field
    return if self.form_field.nil? || self.form_field.is_file_field?
    # remove_file tambem marca o arquivo como alterado, mas so tira o antigo.
    return if self.remove_file? && self.file_cache.blank?
    return unless self.will_save_change_to_file? || self.file_cache.present? ||
      self.file_moved_to_other_field?
    add_error(:file_not_accepted)
  end

  # A linha que ja guarda arquivo passa para outro campo (form_field_id): o
  # arquivo iria junto, e o campo novo nao guarda arquivo.
  def file_moved_to_other_field?
    self.will_save_change_to_form_field_id? && self.file.present?
  end

  # O autosave so valida a linha alterada. Com remove_file no mesmo envio, o
  # arquivo novo numa linha sem arquivo gravado nao altera a coluna, e a linha
  # nem chegaria a validar. So o remove_file cria esse caso (sem ele o arquivo
  # novo altera a coluna), e ele nao consulta o banco; o file_cache, em linha
  # com arquivo gravado, busca o arquivo guardado, e a linha de texto que nao
  # recebeu arquivo nao pode pagar essa busca.
  def changed_for_autosave?
    super || (self.remove_file? && self.form_field && !self.form_field.is_file_field? && self.file_cache.present?)
  end

  def size_of_file
    return unless self.file.present?
    # So o envio novo e medido. Remover tambem muda a coluna, mas o arquivo
    # ainda e o gravado ate o save: medi-lo recusaria tirar um arquivo acima
    # de um limite baixado depois de ele entrar.
    return unless will_save_change_to_file?
    return if remove_file?
    max_size = CustomVariable.max_upload_size_mb
    size = self.file.file.size.to_f
    if size > max_size.megabytes.to_f
      add_error(:filesize, count: max_size)
    end
  end

  def validate_collection_checkbox(configuration)
    if configuration["required"] && self.list.blank?
      add_error(:blank)
    end
    if self.list.present?
      elements = self.list.filter { |x| x.present? }
      mincount = configuration["minselection"].to_i
      if mincount > 0 && elements.length < mincount
        add_error(:minselection, count: mincount)
      end
      maxcount = configuration["maxselection"].to_i
      if maxcount > 0 && elements.length > maxcount
        add_error(:maxselection, count: maxcount)
      end
    end
  end

  def validate_student_field(configuration)
    if configuration["field"] == "photo"
      validate_file_field(configuration, is_photo: true)
    elsif ["special_city", "special_birth_city"].include? configuration["field"]
      validate_city_field(configuration)
    elsif configuration["field"] == "special_address"
      validate_residency_field(configuration)
    else
      validate_value_required(configuration)
    end
    if ["birthdate", "identity_expedition_date"].include? configuration["field"]
      validate_date_field(configuration)
    end
  end

  def validate_city_field(configuration)
    validate_value_required(configuration)
    return if self.value.blank?
    values = self.value.split(" <$> ")
    if configuration["required"] && values[0].blank?
      add_error(:city_blank)
    end
    if configuration["state_required"] && values[1].blank?
      add_error(:state_blank)
    end
    if configuration["country_required"] && values[2].blank?
      add_error(:country_blank)
    end
  end

  def validate_residency_field(configuration)
    validate_value_required(configuration)
    return if self.value.blank?
    values = self.value.split(" <$> ")
    if configuration["required"] && values[0].blank?
      add_error(:street_blank)
    end
    if configuration["number_required"] && values[1].blank?
      add_error(:number_blank)
    end
  end

  def validate_value_required(configuration)
    if configuration["required"] && self.value.blank?
      add_error(:blank)
    end
  end

  def validate_number_field(configuration)
    return true if self.value.blank?
    !!Float(self.value)
  rescue
    add_error(:invalid_number)
  end

  def validate_date_field(configuration)
    return if self.value.blank?
    # A year of two digits would be read as one of the first century
    format_ok = self.value.match(/^\d{1,2}\/\d{1,2}\/\d{4}$/)
    parseable = Date.strptime(self.value, "%d/%m/%Y") rescue false
    if !format_ok || !parseable
      add_error(:invalid_date)
    end
  end

  # Extensoes, com o ponto, que o campo da foto do aluno aceita. A foto vai para
  # o cadastro do aluno, e vale o que a configuracao do campo e o ProfileUploader
  # tem em comum ou, sem nada em comum, a lista inteira do ProfileUploader. O jpg
  # vale sempre, porque e o formato da foto tirada pela webcam. O navegador
  # (_as_student_photo) confere por esta mesma lista.
  def self.photo_extensions(configuration)
    accepted = ProfileUploader.new.extension_allowlist
    configured = Array(configuration["values"]).map { |ext| ext.to_s.strip.downcase.delete_prefix(".") }
    common = accepted & configured
    extensions = common.empty? ? accepted : common | ["jpg"]
    extensions.map { |ext| ".#{ext}" }
  end

  def validate_file_field(configuration, is_photo: false)
    # O arquivo marcado para remocao ainda esta no campo durante a validacao:
    # o CarrierWave so o tira ao gravar.
    if configuration["required"] && (self.file.blank? || self.file.file.blank? || self.remove_file?)
      add_error(:blank)
    end
    return if self.file.blank? || self.file.file.blank?
    filename = self.file.filename.downcase
    if is_photo
      # So o envio novo: a foto gravada quando a lista era outra fica como esta.
      return unless self.unsaved_upload? || self.file_moved_to_other_field?
      extensions = self.class.photo_extensions(configuration)
      add_error(:extension, valid: extensions.join(", ")) unless filename.end_with?(*extensions)
    elsif configuration["values"]
      if configuration["values"].none? { |ext| filename.end_with?(ext.downcase) }
        add_error(:extension, valid: configuration["values"].join(", "))
      end
    elsif DEFAULT_FILE_EXTENSIONS.none? { |ext| filename.end_with?(".#{ext}") }
      add_error(:extension, valid: DEFAULT_FILE_EXTENSIONS.join(", "))
    end
  end

  # Se o campo sincronizado com o e-mail pode ser oferecido como campo de
  # e-mail do navegador, que nao deixa enviar o formulario enquanto o valor
  # nao e endereco. O valor gravado antes da conferencia do formato, que nao
  # e endereco, vai como texto: o candidato tem de conseguir editar o resto
  # (AdmissionApplication valida so o endereco novo ou alterado). O navegador
  # tira o espaco em volta antes de conferir.
  def offered_as_email_input?
    return false if self.form_field&.sync != Admissions::FormField::SYNC_EMAIL

    self.value.blank? || self.value.strip.match?(URI::MailTo::EMAIL_REGEXP)
  end

  def to_label
    return "-" if self.form_field.blank?
    name = self.form_field.name
    return "#{name}: #{self.file}" if self.file.present?
    return "#{name}: #{self.list}" if self.list.present?
    return "#{name}: #{self.value}" if self.value.present?
    "#{name}: -"
  end

  def to_text(blank: "-", field_type: nil, custom: {})
    return blank if self.form_field.blank?
    form_field = self.form_field
    field_type ||= form_field.field_type
    if custom[field_type].present?
      return custom[field_type].call(self, form_field)
    end
    case field_type
    when Admissions::FormField::COLLECTION_CHECKBOX
      default_values = form_field.get_values_map("default_values")
      original_value = form_field.get_values_map("values")
      values_map = original_value.merge(default_values)
      return blank if self.list.blank?
      values = self.list.filter_map { |x| values_map[x] if x.present? }
      values.join(", ")
    when Admissions::FormField::SELECT, Admissions::FormField::RADIO
      return blank if self.value.blank?
      values = form_field.get_values_map("values")
      values[self.value]
    when Admissions::FormField::FILE
      return blank if self.file.blank? || self.file.file.blank?
      Rails.application.routes.url_helpers.download_url(
        self.file.medium_hash,
        host: ENV["RAILS_RELATIVE_URL_ROOT"]
      )
    when Admissions::FormField::STUDENT_FIELD
      configuration = self.form_field.config_hash
      if ["special_city", "special_birth_city"].include? configuration["field"]
        self.to_text(
          blank: blank, field_type: Admissions::FormField::CITY, custom: custom)
      elsif configuration["field"] == "special_address"
        self.to_text(
          blank: blank, field_type: Admissions::FormField::RESIDENCY, custom: custom)
      elsif configuration["field"] == "special_majors"
        self.to_text(
          blank: blank, field_type: Admissions::FormField::SCHOLARITY, custom: custom)
      elsif configuration["field"] == "photo"
        self.to_text(
          blank: blank, field_type: Admissions::FormField::FILE, custom: custom)
      else
        self.to_text(
          blank: blank, field_type: Admissions::FormField::STRING, custom: custom)
      end
    when Admissions::FormField::CITY
      return blank if self.value.blank?
      values = (self.value || "").split(" <$> ")
      (3 - values.length).times { values << "" }
      values.join(", ")
    when Admissions::FormField::RESIDENCY
      return blank if self.value.blank?
      values = (self.value || "").split(" <$> ")
      values.join(", ")
    when Admissions::FormField::SCHOLARITY
      return blank if self.scholarities.blank?
      values = form_field.get_values_map("values")
      statuses = form_field.get_values_map("statuses")
      self.scholarities.map do |scholarity|
        scholarity.to_label(values: values, statuses: statuses)
      end.join("; ")
    else
      return blank if self.value.blank?
      self.value
    end
  end

  def simple_value
    if self.file.present? && self.file.file.present?
      self.file
    elsif !self.list.nil?
      self.list
    else
      self.value
    end
  end

  def add_error(error, **options)
    return if self.form_field.nil?
    attribute = :value
    if self.form_field.field_type == Admissions::FormField::FILE
      attribute = :file
    elsif self.form_field.field_type == Admissions::FormField::COLLECTION_CHECKBOX
      attribute = :list
    end
    if self.class.respond_to?(:i18n_scope)
      i18n_scope = self.class.i18n_scope.to_s
      defaults = self.class.lookup_ancestors.flat_map do |klass|
        [ :"#{i18n_scope}.errors.models.#{klass.model_name.i18n_key}.#{error}" ]
      end
      defaults << :"#{i18n_scope}.errors.messages.#{error}"

      catch(:exception) do
        translation = I18n.translate(defaults.first, **options.merge(default: defaults.drop(1), throw: true))
        return self.errors.add(
          attribute, I18n.t(
            "activerecord.errors.full_messages.format",
            attribute: self.form_field.name,
            message: translation
          )
        ) unless translation.nil?
      end unless options[:message]
    else
      defaults = []
    end
    defaults << :"errors.messages.#{error}"
    key = defaults.shift
    defaults = options.delete(:message) if options[:message]
    options[:default] = defaults
    self.errors.add(attribute, I18n.t(
      "activerecord.errors.full_messages.format",
      attribute: self.form_field.name,
      message: I18n.translate(key, **options)
    ))
  end

  def set_model_field(
    update_log, model, model_attribute, simple: nil, to_string: :to_s)
    value = model.public_send(model_attribute)
    simple ||= self.simple_value
    if value.present? && (value_s = value.send(to_string)) != simple.send(to_string)
      message = "#{model.class.record_i18n_attr(model_attribute)} alterado."
      message += " Valor anterior: #{value_s}" if value_s.size < 5000
      update_log << message
    end
    model.assign_attributes(model_attribute => simple) if simple.present?
  end

  def set_model_place_field(
    place_cls, place, update_log, model, model_attribute, not_found, args
  )
    place ||= place_cls.search_name(**args).first
    if place.nil?
      update_log << not_found
    else
      self.set_model_field(
        update_log, model, model_attribute, simple: place,
        to_string: :full_name
      )
    end
  end

  def get_type
    self.form_field.get_type
  end

  def self.convert_value(value, type)
    case type
    when "number"
      self.convert_number(value)
    when "string"
      self.convert_string(value)
    when "date"
      self.convert_date(value)
    else
      value
    end
  end

  def self.convert_string(value)
    value.to_s
  rescue
    nil
  end

  def self.convert_number(value)
    value.to_f
  rescue
    nil
  end

  def self.convert_date(value)
    Date.strptime(value, "%d/%m/%Y")
  rescue
    nil
  end
end
