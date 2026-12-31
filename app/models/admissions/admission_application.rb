# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class Admissions::AdmissionApplication < ActiveRecord::Base
  has_paper_trail

  attr_accessor :non_persistent

  APPROVED = record_i18n_attr("statuses.approved")
  REPROVED = record_i18n_attr("statuses.reproved")
  CANCELED = record_i18n_attr("statuses.canceled")
  ERROR = record_i18n_attr("statuses.error")

  SHADOW_FIELDS = Set[
    "name", "token", "email", "status", "identifier", "phase_name",
    "requested_letters", "filled_letters"
  ]
  SHADOW_FIELDS_MAP = SHADOW_FIELDS.index_by do |field|
    record_i18n_attr(field)
  end

  END_OF_PHASE_STATUSES = [APPROVED, REPROVED, CANCELED]
  STATUSES = [APPROVED, REPROVED, CANCELED, ERROR]

  scope :non_consolidated, -> {
    where(
      arel_table[:status].eq(nil).or(
        arel_table[:status].eq(ERROR)
      )
    )
  }

  scope :ready_for_consolidation, ->(phase_id, user_id = nil) {
    if phase_id.nil?
      non_consolidated.includes(:filled_form)
      .where(filled_form: { is_filled: true })
    else
      non_consolidated.where.not(
        id: Admissions::AdmissionPendency.pendencies(phase_id, user_id)
          .select(:admission_application_id)
      )
    end
  }

  # The following scopes are used dinamically by _phase_status_form.html.erb
  scope :fill_pendency, ->(phase_id) {
    non_consolidated.includes(:filled_form)
      .where(filled_form: { is_filled: false })
  }

  scope :missing_committee, ->(phase_id) { non_consolidated.where(
    id: Admissions::AdmissionPendency.missing_committee(phase_id)
      .select(:admission_application_id)
  )}

  scope :member_pendency, ->(phase_id) { non_consolidated.where(
    id: Admissions::AdmissionPendency.member_pendency(phase_id)
      .select(:admission_application_id)
  )}

  scope :shared_pendency, ->(phase_id) { non_consolidated.where(
    id: Admissions::AdmissionPendency.shared_pendency(phase_id)
      .select(:admission_application_id)
  )}

  scope :candidate_pendency, ->(phase_id) { non_consolidated.where(
    id: Admissions::AdmissionPendency.candidate_pendency(phase_id)
      .select(:admission_application_id)
  )}

  has_many :letter_requests, dependent: :delete_all,
    class_name: "Admissions::LetterRequest"
  has_many :evaluations, dependent: :destroy,
    class_name: "Admissions::AdmissionPhaseEvaluation"
  has_many :results, dependent: :destroy,
    class_name: "Admissions::AdmissionPhaseResult"
  has_many :rankings, dependent: :destroy,
    class_name: "Admissions::AdmissionRankingResult"
  has_many :pendencies, dependent: :destroy,
    class_name: "Admissions::AdmissionPendency"

  belongs_to :admission_process, optional: false,
    class_name: "Admissions::AdmissionProcess"
  belongs_to :filled_form, optional: false,
    class_name: "Admissions::FilledForm"
  belongs_to :admission_phase, optional: true,
    class_name: "Admissions::AdmissionPhase"
  belongs_to :student, optional: true
  belongs_to :enrollment, optional: true


  accepts_nested_attributes_for :filled_form,
    allow_destroy: true
  accepts_nested_attributes_for :letter_requests, reject_if: :all_blank,
    allow_destroy: true
  accepts_nested_attributes_for :evaluations
  accepts_nested_attributes_for :results
  accepts_nested_attributes_for :rankings

  # O limite e o da coluna: sem ele o banco recusa depois da validacao, e a
  # tela interna volta sem o tratamento do arquivo recebido.
  validates :name, presence: true
  validates :name, length: { maximum: 255 }
  validates :email, presence: true
  # O e-mail e para onde o codigo de identificacao viaja: texto que nao e
  # endereco deixa o candidato sem ele. A conferencia -- do formato e de que o
  # processo nao tem outra inscricao com o endereco -- vale para o endereco
  # novo ou alterado (email_address_changed?), para que a inscricao gravada
  # antes dela continue editavel no resto: a que tem endereco fora do formato,
  # e a que repete o endereco de outra num processo que deixou de aceitar a
  # repeticao. O formato e o que o campo de e-mail do navegador aceita, que
  # nao limita o tamanho; o limite e o da coluna.
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true,
    if: :email_address_changed?
  validates :email, length: { maximum: 255 }, if: :email_address_changed?
  validates_uniqueness_of :email, scope: :admission_process_id, if: ->(apply) {
    apply.admission_process.present? &&
    !apply.admission_process.allow_multiple_applications &&
    apply.email_address_changed?
  }

  validate :number_of_letters_in_filled_form, if: :letter_quantity_due?

  before_validation :strip_email
  after_validation :hold_email_change_for_confirmation
  before_save :forget_email_change_when_email_changes
  before_save :renew_token_when_email_changes
  before_save :set_token

  def self.pendency_condition(user = nil)
    user ||= current_user
    return ["0 = -1"] if user.blank?
    return ["0 = -1"] if user.cannot?(:read_pendencies, Admissions::AdmissionApplication)

    candidate_arel = Admissions::AdmissionApplication.arel_table
    pendency_arel = Admissions::AdmissionPendency.arel_table
    pendencies_query = pendency_arel.where(
      pendency_arel[:status].eq(Admissions::AdmissionPendency::PENDENT)
      .and(pendency_arel[:admission_phase_id].eq(candidate_arel[:admission_phase_id]))
      .and(pendency_arel[:user_id].eq(user.id))
    ).project(pendency_arel[:admission_application_id])
    [candidate_arel[:id].in(pendencies_query).to_sql]
  end

  def self.phase_condition(phase_id = nil)
    candidate_arel = Admissions::AdmissionApplication.arel_table
    [candidate_arel[:admission_phase_id].eq(phase_id).to_sql]
  end

  # Ligado por fill_forms quando quem submete e o candidato e a pagina lhe
  # oferece a inscricao, com as cartas.
  attr_accessor :main_form_sent_by_candidate

  # A quantidade de cartas e cobrada de quem pode acerta-la: do candidato que
  # envia a inscricao, e de quem acrescenta ou remove carta. O parecer, o
  # cancelamento, a consolidacao e o resto nao dependem dela, porque o edital
  # pode mudar o minimo ou o maximo depois do envio. A carta que entra ou sai
  # neste save esta em memoria: nao ha o que buscar no banco.
  def letter_quantity_due?
    main_form_sent_by_candidate ||
      association(:letter_requests).target.any? { |letter| letter.new_record? || letter.marked_for_destruction? }
  end

  def number_of_letters_in_filled_form
    return if self.filled_form.blank?
    return if self.admission_process.blank?
    return if !self.admission_process.has_letters
    return if !self.filled_form.is_filled

    min_count = self.admission_process.min_letters.to_i
    max_count = self.admission_process.max_letters.to_i
    count = self.letter_requests.reject(&:marked_for_destruction?).size
    if count < min_count
      self.errors.add(:base, :min_letters, count: min_count)
    end
    if max_count > 0 && count > max_count
      self.errors.add(:base, :max_letters, count: max_count)
    end
  end

  # O rotulo leva o identificador, nao o codigo: ele aparece em toda tela que
  # cita a candidatura, e o codigo inteiro e a credencial do candidato.
  def to_label
    "#{self.name} - #{self.identifier}"
  end

  def requested_letters
    self.letter_requests.count
  end

  def filled_letters
    self.letter_requests
       .includes(:filled_form)
       .where(filled_form: { is_filled: true }).count
  end

  def missing_letters?
    return false if !self.admission_process.has_letters
    filled_letters = self.letter_requests.count do |letter|
      letter.filled_form.is_filled
    end
    filled_letters < self.admission_process.min_letters.to_i
  end

  def prepare_missing_letters
    process = self.admission_process
    if process.has_letters
      min_letters = process.min_letters.to_i
      # O pedido que voltou preenchido (refill_form) so existe em memoria.
      letters = refilled? ? self.letter_requests.reject(&:marked_for_destruction?).size : self.letter_requests.count
      new_letters = min_letters - letters
      if new_letters > 0
        new_letters.times do
          self.letter_requests.new
        end
      end
    end
  end

  def satisfies_condition(form_condition, fields: nil, should_raise: nil, default: true)
    Admissions::FormCondition.check_truth(
      form_condition, should_raise: should_raise, default: default
    ) do |name|
      next fields[name] if fields.present?
      (
        Admissions::FilledFormField.includes(:form_field)
          .includes(filled_form: :admission_phase_result)
          .where(
            filled_form: { admission_phase_results: {
              admission_application_id: self.id
            } },
            form_field: { name: name }
          ).order(updated_at: :desc, id: :desc).first ||
        Admissions::FilledFormField.includes(:form_field)
          .includes(filled_form: :admission_application)
          .where(
            filled_form: { admission_applications: { id: self.id } },
            form_field: { name: name }
          ).first ||
        Admissions::FilledFormField.includes(:form_field)
          .includes(filled_form: :admission_ranking_result)
          .where(
            filled_form: { admission_ranking_results: {
              admission_application_id: self.id
            } },
            form_field: { name: name }
          ).order(updated_at: :desc, id: :desc).first ||
        self.attribute_as_field(name.to_s)
      )
    end
  end

  def attribute_as_field(attrib, attrib_name: nil)
    attrib = SHADOW_FIELDS_MAP[attrib] || attrib
    return nil if !SHADOW_FIELDS.include? attrib
    attrib_name ||= record_i18n_attr(attrib)
    Admissions::FilledFormField.new(
      value: self.send(attrib),
      form_field: Admissions::FormField.new(
        name: attrib_name,
        field_type: Admissions::FormField::STRING
      )
    )
  end

  def fields_hash
    field_objects = {}
    SHADOW_FIELDS.each do |attrib|
      [attrib.to_s, record_i18n_attr(attrib)].each do |attrib_name|
        field_objects[attrib_name] = self.attribute_as_field(attrib, attrib_name:)
      end
    end
    self.filled_form.to_fields_hash(field_objects)
    self.results.each do |result|
      result.filled_form.to_fields_hash(field_objects)
    end
    self.ordered_rankings.each do |ranking|
      ranking.filled_form.to_fields_hash(field_objects)
    end
    field_objects
  end

  def consolidate_phase(phase)
    if phase.nil?
      return { status: APPROVED, status_message: nil }
    end
    field_objects = nil
    if phase.consolidation_form.present?
      field_objects = self.fields_hash
      committees = self.evaluations.where(admission_phase_id: phase.id).filter_map do |ev|
        next if !ev.filled_form.is_filled
        ev.filled_form.to_fields_hash.transform_values do |v|
          v.simple_value
        end
      end
      vars = {
        process: self.admission_process,
        application: self,
        committees: committees,
      }
      phase_result = Admissions::AdmissionPhaseResult.find_or_create_by(
        admission_phase_id: phase.id,
        admission_application: self,
        mode: Admissions::AdmissionPhaseResult::CONSOLIDATION
      )
      begin
        phase_result.filled_form.consolidate(
          field_objects: field_objects,
          vars: vars
        )
        phase_result.filled_form.is_filled = true
      rescue => err
        return { status: ERROR, status_message: err }
      ensure
        phase_result.save!
      end
    end
    begin
      if self.satisfies_condition(
        phase.approval_condition, fields: field_objects,
        should_raise: Admissions::FormCondition::RAISE_PHASE
      )
        { status: APPROVED, status_message: nil }
      elsif self.satisfies_condition(
        phase.keep_in_phase_condition, fields: field_objects,
        should_raise: Admissions::FormCondition::RAISE_PHASE,
        default: false
      )
        {}
      else
        { status: REPROVED, status_message: nil }
      end
    rescue => err
      { status: ERROR, status_message: err }
    end
  end

  def consolidate_phase!(phase)
    result = self.consolidate_phase(phase)
    self.update!(result)
    result[:status]
  end

  def descriptive_status
    if self.status.present?
      return self.status if self.status_message.blank?
      return "#{self.status}: #{self.status_message}"
    end
    pendencies = []
    [
      Admissions::AdmissionPendency::SHARED,
      Admissions::AdmissionPendency::CANDIDATE,
    ].each do |pendency_mode|
      if self.pendencies.where(
        admission_phase_id: self.admission_phase_id,
        mode: pendency_mode,
        status: Admissions::AdmissionPendency::PENDENT
      ).first.present?
        pendencies << pendency_mode
      end
    end
    if self.pendencies.where(
      admission_phase_id: self.admission_phase_id,
      user_id: nil,
      mode: Admissions::AdmissionPendency::MEMBER
    ).first.present?
      pendencies << "Sem comitê válido"
    else
      self.pendencies.where(
        admission_phase_id: self.admission_phase_id,
        mode: Admissions::AdmissionPendency::MEMBER,
        status: Admissions::AdmissionPendency::PENDENT
      ).each do |pendency|
        pendencies << pendency.user.name
      end
    end
    return "Pendente: #{pendencies.join(", ")}" if pendencies.present?
    return "Pendente" if self.admission_phase_id.nil? && !self.filled_form.is_filled
    "Pronto para consolidação"
  end

  def candidate_can_edit
    if !self.filled_form.is_filled
      return nil if !self.admission_process.is_open?
      return [:new, {}]
    end
    candidate_form = self.admission_phase.try(:candidate_form)
    if candidate_form.present?
      existing = self.results.where(
        admission_phase_id: self.admission_phase_id,
        mode: Admissions::AdmissionPhaseResult::CANDIDATE
      ).first
      if existing.blank? || !existing.filled_form.is_filled
        return [:new_phase, phase: self.phase_name]
      else
        return [:edit_phase, phase: self.phase_name]
      end
    end
    return [:edit, {}] if self.admission_process.is_open_to_edit?
    # ToDo: :edit if edit is enabled for candidate
    nil
  end

  def students_by_cpf
    cpf = self.filled_form.try(:find_cpf_field).try(:value)
    return Student.none if cpf.blank?
    cpf = cpf.delete(".").delete("-").strip
    Student.where("
      TRIM(REPLACE(
        REPLACE(`students`.`cpf`, '.', ''),
        '-', ''
      )) = :cpf
    ", { cpf: cpf })
  end

  def students_by_email
    email = self.email.strip.downcase
    Student.where('
      TRIM(
        LOWER(`students`.`email`)
      ) = :email
    ', { email: email })
  end

  def students
    by_cpf = self.students_by_cpf.all
    by_email = self.students_by_email.all
    by_cpf_and_email = by_cpf & by_email
    by_cpf = by_cpf - by_cpf_and_email
    by_email = by_email - by_cpf_and_email
    result = {}
    result[:cpf_and_email] = by_cpf_and_email if by_cpf_and_email.present?
    result[:cpf] = by_cpf if by_cpf.present?
    result[:email] = by_email if by_email.present?
    result
  end

  def assign_form(
    params,
    has_letter_forms: false,
    has_phases: false,
    has_rankings: false,
    can_edit_override: false,
    check_candidate_permission: false,
    committee_permission_user: nil
  )
    submitted_forms = fill_forms(
      params, has_letter_forms:, has_phases:, has_rankings:,
      can_edit_override:, check_candidate_permission:, committee_permission_user:
    )
    if self.valid?
      submitted_forms.each do |form|
        pendency_success = form[:pendency_success]
        next if pendency_success.blank?
        Admissions::AdmissionPendency.where(pendency_success).update_all(
          status: Admissions::AdmissionPendency::OK
        )
      end
    else
      restore_filled_marks(submitted_forms)
    end
  end

  # Poe na candidatura, em memoria, o que o envio traz, e devolve os
  # formularios submetidos, cada um ja marcado como preenchido, com a marca
  # que tinha antes (was_filled).
  def fill_forms(
    params,
    has_letter_forms: false,
    has_phases: false,
    has_rankings: false,
    can_edit_override: false,
    check_candidate_permission: false,
    committee_permission_user: nil,
    refilling: false
  )
    # Os parametros so alcancam o que a tela oferece a quem submete. Cada
    # formulario de fase vai para o objeto que prepare_application_forms marca
    # como editavel, e o resto e descartado; o formulario principal, com o nome
    # e o e-mail que a tela mostra junto dele, e as cartas seguem
    # can_edit_main_form?. O template e o formulario preenchido de cada objeto
    # sao os do servidor, nunca os que vem nos parametros. E so quem tem a
    # edicao total desliga a submissao de um formulario (enable_submission):
    # para os demais a tela submete sempre, e o parametro que diz outra coisa
    # nao veio dela.
    params = params.to_h.with_indifferent_access
    always_submitted = !can_edit_override
    self.email_change_needs_confirmation = check_candidate_permission
    phase_params = {
      results: params.delete(:results_attributes),
      evaluations: params.delete(:evaluations_attributes),
    }
    rankings_params = params.delete(:rankings_attributes)
    can_edit_main_form = self.can_edit_main_form?(can_edit_override:, check_candidate_permission:)
    self.main_form_sent_by_candidate = check_candidate_permission && can_edit_main_form
    if can_edit_main_form
      if params[:filled_form_attributes].present?
        params[:filled_form_attributes] = sanitize_filled_form_params(
          self.filled_form, params[:filled_form_attributes], always_submitted:, refilling:
        )
      end
      if params[:letter_requests_attributes].present?
        # Quem responde a carta e o recomendador. Pela tela interna, o
        # formulario da carta ainda nao respondida so e de quem tem a edicao
        # total, que a preenche no lugar dele; os demais editam a ja
        # respondida (_candidate_forms oferece a mesma coisa). O da carta de
        # pedido novo ainda nao tem modelo para voltar preenchido.
        params[:letter_requests_attributes] = sanitize_nested_filled_forms(
          params[:letter_requests_attributes], self.letter_requests, always_submitted:, refilling:
        ) { |letter_request| refilling && letter_request.nil? ? false : can_edit_override || letter_request&.answered? }
        if !check_candidate_permission && !can_edit_override
          params[:letter_requests_attributes] =
            keep_unanswered_letter_requests(params[:letter_requests_attributes])
        end
      end
    else
      params.delete(:filled_form_attributes)
      params.delete(:letter_requests_attributes)
      params.delete(:name)
      params.delete(:email)
    end
    if can_edit_override && rankings_params.present?
      params[:rankings_attributes] = sanitize_nested_filled_forms(
        rankings_params, self.rankings, always_submitted:
      )
    end
    self.assign_attributes(params)
    all_forms = []
    if self.filled_form.try(:enable_submission) == "1"
      self.filled_form.prepare_missing_fields
      self.filled_form.sync_fields_after(self)
      all_forms << {
        was_filled: self.filled_form.is_filled,
        mode: :main,
        object: self
      }
      self.filled_form.is_filled = true
    end
    # O e-mail e o endereco para onde a recuperacao manda o codigo. Pela tela
    # interna so o troca quem tem a edicao total; o comite que a fase deixa
    # editar o candidato altera o resto do formulario.
    if !check_candidate_permission && !can_edit_override && self.email_changed?
      self.email = self.email_was
      # O campo do formulario sincronizado com o e-mail volta junto, senao a
      # ficha mostraria um endereco e a candidatura teria outro.
      self.filled_form.sync_fields_before(self) if self.filled_form.try(:enable_submission) == "1"
    end
    if has_letter_forms
      self.letter_requests.each do |letter_request|
        if letter_request.filled_form.try(:enable_submission) == "1"
          # O nome, o e-mail e o telefone do pedido chegam pelo campo do
          # pedido e pelo campo da carta sincronizado com cada um, que a tela
          # manda com o valor de antes. O campo do pedido, quando quem edita o
          # alterou, e o que vale.
          requested = Admissions::FormField::SYNCS_MAP.values
            .select { |attribute| letter_request.attribute_changed?(attribute) }
            .index_with { |attribute| letter_request[attribute] }
          letter_request.filled_form.sync_fields_after(letter_request)
          if requested.any?
            letter_request.assign_attributes(requested)
            letter_request.filled_form.sync_fields_before(letter_request)
          end
          all_forms << {
            was_filled: letter_request.filled_form.is_filled,
            mode: :letter,
            object: letter_request
          }
          letter_request.filled_form.is_filled = true
        end
      end
    end
    # Depois dos formularios de carta: o endereco que fica no pedido e o que
    # a regra do codigo de acesso confere, venha do campo do pedido ou do
    # campo da carta.
    if params[:letter_requests_attributes].present?
      # Quem abre o link preenche a carta no lugar do recomendador: pela tela
      # interna, como no e-mail da candidatura, so quem tem a edicao total o
      # manda para outro endereco. O candidato troca o da propria inscricao.
      if !check_candidate_permission && !can_edit_override
        self.letter_requests.each(&:keep_email_while_unanswered)
      end
      self.letter_requests.each(&:follow_email_change)
    end
    if has_phases
      self.admission_process.phases.order(:order).each do |p|
        phase = p.admission_phase
        app_forms = phase.prepare_application_forms(
          self,
          can_edit_override:,
          check_candidate_permission:,
          committee_permission_user:
        )
        app_forms[:phase_forms].each do |phase_form|
          # Do not solve pendency if form was not available to user
          next if !phase_form[:can_edit_form]
          entry = phase_form_params(phase_params[phase_form[:field]], phase_form)
          # Do not solve pendency if the user did not submit this form
          next if entry.nil?
          if entry[:filled_form_attributes].present?
            # prepare_application_forms ja montou um campo vazio para cada
            # campo do template; o campo enviado sem id viraria um segundo.
            filled_form = phase_form[:object].filled_form
            filled_form.fields.reset
            phase_form[:object].assign_attributes(
              filled_form_attributes: sanitize_filled_form_params(
                filled_form, entry[:filled_form_attributes], always_submitted:, refilling:
              )
            )
            filled_form.prepare_missing_fields
          end
          # Do not solve pendency if form submission was disabled
          next if phase_form[:object].filled_form.try(:enable_submission) != "1"
          phase_form[:was_filled] = phase_form[:object].filled_form.is_filled
          phase_form[:object].filled_form.is_filled = true
          all_forms << phase_form
        end
        break if app_forms[:latest_available_phase]
      end
    end
    if has_rankings
      self.ordered_rankings.each do |ranking|
        next if !ranking.filled_form.is_filled
        next if !can_edit_override
        next if ranking.filled_form.try(:enable_submission) != "1"
        ranking.filled_form.prepare_missing_fields
        all_forms << {
          was_filled: ranking.filled_form.is_filled,
          mode: :ranking,
          object: ranking
        }
        ranking.filled_form.is_filled = true
      end
    end

    all_forms
  end
  private :fill_forms

  # Poe em memoria, sem gravar nem validar, o que o envio recusado trazia para
  # os formularios que quem o mandou pode editar agora: a pagina volta com eles
  # como a pessoa os deixou. E o mesmo caminho da gravacao (fill_forms): o que
  # a gravacao nao aceitaria tambem nao volta. Ficam de fora o arquivo, que o
  # navegador so manda de novo se a pessoa o escolher, e o ranking, que a
  # pagina le do banco (ordered_rankings). Responde se o envio coube: o que
  # cita registro que nao existe mais nao cabe, e a candidatura fica como esta
  # gravada.
  def refill_form(params, can_edit_override: false, check_candidate_permission: false, committee_permission_user: nil)
    params = Admissions::RefusedSubmission.plain(params.to_h).except(:rankings_attributes)
    submitted_forms = fill_forms(
      params, has_letter_forms: !check_candidate_permission, has_phases: self.admission_phase.present?,
      can_edit_override:, check_candidate_permission:, committee_permission_user:, refilling: true
    )
    restore_filled_marks(submitted_forms)
    submitted_forms.each { |form| form[:object].filled_form.refilled = true }
    @refilled = true
  rescue ActiveRecord::RecordNotFound
    reload
    false
  end

  # Se a candidatura tem em memoria o que veio num envio recusado.
  def refilled?
    @refilled.present?
  end

  def update_student(student, field_objects: nil, only_photo: false)
    field_objects ||= self.fields_hash
    sync_name = nil
    sync_email = nil
    update_log = []
    field_objects.each do |key, filled_field|
      form_field = filled_field.form_field
      sync_name = filled_field if form_field.sync == Admissions::FormField::SYNC_NAME
      sync_email = filled_field if form_field.sync == Admissions::FormField::SYNC_EMAIL
      next if form_field.field_type != Admissions::FormField::STUDENT_FIELD
      config = form_field.config_hash
      student_field = config["field"]
      next if only_photo && student_field != "photo"
      sync_name = false if student_field == "name"
      sync_email = false if student_field == "email"
      if student_field == "photo"
        if filled_field.file.present? && filled_field.file.file.present?
          # O campo do formulario confere so a extensao, e so do envio novo: a
          # candidatura antiga pode guardar outro formato, e o conteudo pode nao
          # ser o que a extensao diz.
          refusal = student.photo.refusal_reason(filled_field.file.file)
          if refusal
            update_log << "#{form_field.name}/Foto da candidatura não copiada: " \
              "#{Student.record_i18n_attr("photo")} #{refusal}"
            next
          end
          if student.photo.file.present? && filled_field.file.identifier != student.photo.identifier
            old_url = Rails.application.routes.url_helpers.download_path(
              student.photo.medium_hash,
            )
            update_log << "#{form_field.name}/Foto alterada. Foto anterior: #{old_url}"
          end
          student.photo.retrieve_from_store!(filled_field.file.identifier)
        end
      elsif student.has_attribute?(student_field)
        filled_field.set_model_field(update_log, student, student_field)
      elsif student_field == "special_address"
        simple = filled_field.simple_value.split(" <$> ").join(", ")
        filled_field.set_model_field(update_log, student, "address", simple:)
      elsif student_field == "special_city"
        values = (filled_field.value || "").split(" <$> ")
        (3 - values.length).times { values << "" }
        if values.any? { |x| x.present? }
          filled_field.set_model_place_field(
            City, nil, update_log, student, "city",
            "#{form_field.name}/Cidade de candidatura não encontrada: #{values.join(", ")}",
            city: values[0], state: values[1], country: values[2]
          )
        end
      elsif student_field == "special_birth_city"
        values = (filled_field.value || "").split(" <$> ")
        (3 - values.length).times { values << "" }
        if values.any? { |x| x.present? }
          city = filled_field.set_model_place_field(
            City, nil, update_log, student, "birth_city",
            "#{form_field.name}/Cidade de candidatura não encontrada: #{values.join(", ")}",
            city: values[0], state: values[1], country: values[2]
          )
          state = filled_field.set_model_place_field(
            State, city.try(:state), update_log, student, "birth_state",
            "#{form_field.name}/Estado de candidatura não encontrado: #{values[1..].join(", ")}",
            state: values[1], country: values[2]
          )
          filled_field.set_model_place_field(
            Country, state.try(:country), update_log, student, "birth_country",
            "#{form_field.name}/País de candidatura não encontrado: #{values[2]}",
            country: values[2]
          )
        end
      elsif student_field == "special_majors"
        student_majors = student.majors
        filled_field.scholarities.each do |scholarity|
          major = Major.search_name(
            major: scholarity.course,
            institution: scholarity.institution,
            level: scholarity.level
          ).first
          if major.nil?
            update_log << "#{form_field.name}/Curso não encontrado: #{scholarity.to_label}"
          elsif !student_majors.include? major
            student.student_majors.build(major:)
          end
        end
      else
        raise Exceptions::InvalidStudentFieldException.new(
          "Campo de Aluno não encontrado: #{student_field}"
        )
      end
    end
    return if only_photo
    sync_name = self.attribute_as_field("name") if sync_name.nil?
    sync_email = self.attribute_as_field("email") if sync_email.nil?
    sync_name.set_model_field(update_log, student, "name") if sync_name
    sync_email.set_model_field(update_log, student, "email") if sync_email
    if update_log.present?
      student.obs = "" if student.obs.nil?
      student.obs += "\n" if student.obs.present?
      student.obs += "Candidatura #{self.to_label}: \n- #{update_log.join("\n- ")}"
    end
  end

  def update_enrollment(enrollment, field_objects: nil)
    process = self.admission_process
    update_log = []
    [:level, :enrollment_status, :admission_date].each do |attrib|
      process_value = process.send(attrib)
      next if process_value.blank?
      enrollment_value = enrollment.send(attrib)
      enrollment.assign_attributes(attrib => process_value)
      # Compara com o que ficou na matrícula, que leva a admissão ao dia 1 do mês.
      if enrollment_value.present? && enrollment.send(attrib) != enrollment_value
        message = "#{enrollment.class.record_i18n_attr(attrib)} alterado."
        value_s = attrib != :admission_date ? enrollment_value.to_label :
          I18n.localize(enrollment_value, format: :default)
        message += " Valor anterior: #{value_s}"
        update_log << message
      end
    end
    if process.enrollment_number_field.present?
      field_objects ||= self.fields_hash
      filled_field = field_objects[process.enrollment_number_field]
      raise Exceptions::MissingFieldException.new(
        "Campo de número da matrícula definido no edital não encontrado em candidato: #{process.enrollment_number_field}"
      ) if filled_field.blank?
      filled_field.set_model_field(update_log, enrollment, :enrollment_number)
    end
    if update_log.present?
      enrollment.obs = "" if enrollment.obs.nil?
      enrollment.obs += "\n" if enrollment.obs.present?
      enrollment.obs += "Candidatura #{self.to_label}: \n- #{update_log.join("\n- ")}"
    end
  end

  def undo_consolidation
    if END_OF_PHASE_STATUSES.include?(self.status)
      set_phase_id = self.admission_phase_id
    else
      phases = [nil] + self.admission_process.phases.order(:order).map do |p|
        p.admission_phase.id
      end
      index = phases.find_index(self.admission_phase_id)
      set_phase_id = phases[index - 1]
    end
    self.pendencies.where(
      status: Admissions::AdmissionPendency::PENDENT,
      admission_phase_id: self.admission_phase_id
    ).delete_all
    self.update!(
      admission_phase_id: set_phase_id,
      status: nil,
      status_message: nil,
    )
    if set_phase_id.present?
      self.results.where(
        mode: Admissions::AdmissionPhaseResult::CONSOLIDATION,
        admission_phase_id: set_phase_id
      ).delete_all
      prev_phase = Admissions::AdmissionPhase.find(set_phase_id)
      prev_phase.update_pendencies
      prev_phase_name = prev_phase.name
    else
      prev_phase_name = "Candidatura"
    end
    prev_phase_name
  end

  def phase_name
    self.admission_phase.try(:name)
  end

  # Mudanca so de caixa ou de espaco em volta nao e outro endereco. A caixa e
  # a das letras sem acento (casecmp): a equivalencia do Unicode junta
  # enderecos que sao caixas diferentes, como "ß" e "ss".
  def email_address_changed?
    email.to_s.strip.casecmp(email_in_database.to_s.strip) != 0
  end

  # A troca de e-mail pedida pelo candidato so vale depois de confirmada pelo
  # endereco novo (#752): quem digitou o endereco errado nao perde a inscricao,
  # porque ate a confirmacao continuam valendo o e-mail e o codigo de antes.
  #
  # O pedido guarda o endereco novo como pendente, e o link de validacao segue
  # para ele. A candidatura guarda so o resumo do codigo do link; o codigo
  # esta na mensagem, que fica, como toda mensagem enviada, no registro de
  # notificacoes. O link vale por EMAIL_CHANGE_VALIDITY, e deixa de valer
  # quando a troca e confirmada, quando o candidato pede outra ou desiste
  # dela, e quando a equipe corrige o e-mail pela tela interna.
  EMAIL_CHANGE_VALIDITY = 2.days

  # Ligado por assign_form quando quem submete e o candidato.
  attr_accessor :email_change_needs_confirmation

  # O codigo do link, logo depois do pedido que o gerou; nil no resto do tempo.
  attr_reader :email_change_token

  def self.email_change_digest_of(token)
    Digest::SHA256.hexdigest(token.to_s)
  end

  # A candidatura que o link de validacao aponta, enquanto ele vale.
  def self.find_by_email_change_token(token)
    return nil if token.blank?

    application = find_by(email_change_digest: email_change_digest_of(token))
    application if application&.email_change_pending?
  end

  def email_change_pending?
    pending_email.present? && email_change_digest.present? &&
      email_change_sent_at.present? && email_change_sent_at > EMAIL_CHANGE_VALIDITY.ago
  end

  # Efetiva a troca pendente. O endereco passa de novo pelo que o e-mail da
  # candidatura exige (formato e unicidade no processo): pode ter sido ocupado
  # depois do pedido. O codigo e renovado por renew_token_when_email_changes,
  # como em toda troca de e-mail, e o campo do formulario sincronizado com o
  # e-mail acompanha. Devolve false, com os erros na candidatura, se a troca
  # nao pode ser feita.
  def confirm_email_change
    return false unless email_change_pending?

    self.email = pending_email
    filled_form.sync_fields_before(self)
    save
  end

  # Sem validacao, porque o pedido acaba como estiver a candidatura; mas com
  # o save, e nao update_columns, para que o fim do pedido fique no historico
  # da candidatura como o pedido ficou.
  def cancel_email_change
    assign_attributes(pending_email: nil, email_change_digest: nil, email_change_sent_at: nil)
    save(validate: false)
  end

  # A parte do codigo que cita a candidatura sem abri-la: os seis primeiros
  # caracteres, unicos dentro do processo (generate_valid_token).
  def identifier
    self.token.to_s[..5]
  end

  # FilledForm#discard_unsaved_uploads em todos os formularios da candidatura
  # que estao na memoria: o que nao foi carregado nao recebeu envio. Chama
  # todos antes de responder; parar no primeiro que descartou deixaria em cache
  # o arquivo dos seguintes, e a tela o mostraria como anexado.
  def discard_unsaved_uploads
    filled_forms = [self.association(:filled_form).target]
    [:letter_requests, :results, :evaluations, :rankings].each do |name|
      self.association(name).target.each do |record|
        filled_forms << record.association(:filled_form).target
      end
    end
    filled_forms.compact.map(&:discard_unsaved_uploads).any?
  end

  def ordered_rankings
    self.rankings.joins(admission_application: { admission_process: :rankings })
      .where("
        `admission_process_rankings`.`ranking_config_id` =
        `admission_ranking_results`.`ranking_config_id`
      ")
      .order(Arel.sql("`admission_process_rankings`.`order` ASC"))
  end

  # Se quem submete pode editar o formulario principal e as cartas. E a mesma
  # regra para a tela, que decide o que oferece, e para assign_form, que decide
  # o que aceita.
  def can_edit_main_form?(can_edit_override: false, check_candidate_permission: false)
    if check_candidate_permission
      self.admission_phase_id.nil? || self.admission_phase.candidate_can_edit
    else
      can_edit_override || self.admission_phase.try(:can_edit_candidate) || false
    end
  end

  # Se a edicao tem algum formulario que quem a abre pode preencher: o
  # principal, com as cartas, ou o de uma das fases que a tela mostra
  # (_candidate_forms). Os rankings so se editam na edicao total, que ja abre o
  # principal.
  def editable_form?(can_edit_override: false, check_candidate_permission: false, committee_permission_user: nil)
    self.can_edit_main_form?(can_edit_override:, check_candidate_permission:) ||
      editable_phase_forms(can_edit_override:, check_candidate_permission:, committee_permission_user:).any?
  end

  # Se o envio traz formulario que quem o manda nao pode editar agora: o
  # principal, com o nome, o e-mail e as cartas, o de uma fase, ou o de um
  # ranking. A edicao total abre todos os formularios das fases percorridas, e
  # so fica fechado para ela o da fase em que a candidatura nao esta mais (a
  # consolidacao foi desfeita). A tela nao manda campo do que mostra para
  # leitura; o envio assim vem, em geral, da pagina aberta antes de a
  # candidatura mudar de fase. O assign_form descartaria o formulario calado, e
  # quem recusa o envio inteiro, antes dele, e o controller.
  def closed_form_submitted?(params, can_edit_override: false, check_candidate_permission: false, committee_permission_user: nil)
    params = params.to_h.with_indifferent_access
    return true if !can_edit_override && params[:rankings_attributes].present?
    if !self.can_edit_main_form?(can_edit_override:, check_candidate_permission:) &&
        params.values_at(:name, :email, :filled_form_attributes, :letter_requests_attributes).any?(&:present?)
      return true
    end

    editable = editable_phase_forms(can_edit_override:, check_candidate_permission:, committee_permission_user:)
    [:results, :evaluations].any? do |field|
      forms = editable.select { |phase_form| phase_form[:field] == field }
      nested_entries(params[:"#{field}_attributes"]).any? do |entry|
        form_submitted?(entry[:filled_form_attributes], can_disable_submission: can_edit_override) &&
          forms.none? { |phase_form| phase_form_entry?(entry, phase_form) }
      end
    end
  end

  # Os formularios de fase que a tela mostra a quem a abre, da primeira fase a
  # atual (_candidate_forms), com can_edit_form nos que ele pode preencher.
  def phase_forms(**permissions)
    return [] if self.admission_phase.nil?

    shown = []
    self.admission_process.phases.order(:order).each do |process_phase|
      app_forms = process_phase.admission_phase.prepare_application_forms(self, **permissions)
      shown.concat(app_forms[:phase_forms])
      break if app_forms[:latest_available_phase]
    end
    shown
  end

  # Se a entrada dos parametros corresponde ao objeto do formulario de fase:
  # pelo id, quando vem, ou pela fase e pelo modo (ou membro), quando nao vem.
  def phase_form_entry?(entry, phase_form)
    object = phase_form[:object]
    return entry[:id].to_s == object.id.to_s if entry[:id].present?
    return false if entry[:admission_phase_id].to_s != object.admission_phase_id.to_s
    if phase_form[:field] == :evaluations
      entry[:user_id].to_s == object.user_id.to_s
    else
      entry[:mode] == object.mode
    end
  end

  private
    def restore_filled_marks(submitted_forms)
      submitted_forms.each { |form| form[:object].filled_form.is_filled = form[:was_filled] }
    end

    def editable_phase_forms(**permissions)
      phase_forms(**permissions).select { |phase_form| phase_form[:can_edit_form] }
    end

    def nested_entries(entries)
      Admissions::FilledForm.nested_entries(entries)
    end

    # Se os parametros de um formulario o submetem. Na edicao total a tela manda
    # os campos escondidos de todos, e a caixa "Habilitar" desligada
    # (enable_submission) diz que o formulario nao faz parte do envio.
    def form_submitted?(attributes, can_disable_submission:)
      return false if attributes.blank?

      !can_disable_submission || attributes[:enable_submission] == "1" || attributes[:fields_attributes].present?
    end

    # Remover o pedido de carta e acrescentar outro da no mesmo que trocar o
    # e-mail dele: o pedido novo recebe o link quando o candidato envia a
    # inscricao de novo. Pela tela interna, sem a edicao total, o pedido ainda
    # nao respondido nao sai e pedido novo nao entra; o resto do envio vale. A
    # entrada sem id e a que o Rails le como pedido novo.
    def keep_unanswered_letter_requests(entries)
      entries.reject { |entry| entry[:id].blank? }.map do |entry|
        letter_request = self.letter_requests.find { |letter| letter.id.to_s == entry[:id].to_s }
        letter_request&.answered? ? entry : entry.except(:_destroy)
      end
    end

    def phase_form_params(entries, phase_form)
      nested_entries(entries).find { |entry| phase_form_entry?(entry, phase_form) }
    end

    def sanitize_filled_form_params(filled_form, attributes, always_submitted:, refilling: false)
      attributes = attributes.except(:form_template_id, :is_filled)
      attributes[:enable_submission] = "1" if always_submitted
      if attributes.key?(:fields_attributes)
        attributes[:fields_attributes] =
          Admissions::FilledForm.submitted_fields(attributes[:fields_attributes])
        attributes[:fields_attributes] = refilled_fields(filled_form, attributes[:fields_attributes]) if refilling
      end
      if filled_form&.persisted?
        attributes[:id] = filled_form.id
      else
        attributes.delete(:id)
      end
      attributes
    end

    # As linhas de campo que voltam para a pagina: sem o arquivo novo (a remocao
    # do gravado volta marcada), e com o id da linha ja gravada do campo. A
    # pagina aberta antes de a linha nascer manda o campo sem id, e devolve-lo
    # assim criaria uma segunda linha na gravacao seguinte.
    def refilled_fields(filled_form, entries)
      stored = filled_form.nil? ? {} : filled_form.fields.select(&:persisted?).index_by { |field| field.form_field_id.to_s }
      entries.map do |entry|
        field = stored[entry[:form_field_id].to_s] if entry[:id].blank?
        entry.except(:file).merge(field ? { id: field.id } : {})
      end
    end

    def sanitize_nested_filled_forms(entries, owners, always_submitted:, refilling: false)
      nested_entries(entries).map do |entry|
        next entry if entry[:filled_form_attributes].blank?
        owner = owners.find { |o| o.persisted? && o.id.to_s == entry[:id].to_s } if entry[:id].present?
        next entry.except(:filled_form_attributes) if block_given? && !yield(owner)
        entry.merge(
          filled_form_attributes: sanitize_filled_form_params(
            owner&.filled_form, entry[:filled_form_attributes], always_submitted:, refilling:
          )
        )
      end
    end

    # O codigo e a credencial da inscricao: cada caractere sai do gerador
    # criptografico. O sample sem `random:` usa o gerador comum do Ruby, cuja
    # sequencia se reconstroi a partir de saidas observadas.
    def generate_token
      alphabet = "2346789BCDFGHJKMPQRTVWXY".chars
      18.times.map { alphabet.sample(random: SecureRandom) }
        .insert(6, "-").insert(13, "-").join("")
    end

    def generate_valid_token
      token = generate_token
      while Admissions::AdmissionApplication.exists?(token: token) ||
          Admissions::AdmissionApplication.where(
            "admission_process_id = ? AND token LIKE ?",
            self.admission_process_id, "#{token[..6]}%"
          ).first.present?
        # Token must be globally unique
        # First 6 digits of token must be unique for process
        token = generate_token
      end
      token
    end

    # O espaco em volta nao e parte do endereco. So no endereco que chega: o
    # gravado com espaco pela tela antiga fica como esta, senao o save de
    # qualquer outra coisa o alteraria.
    def strip_email
      return unless email_changed?

      self.email = email.strip if email.is_a?(String) && email != email.strip
    end

    # O endereco que o candidato pediu ja passou pela validacao do e-mail da
    # candidatura (formato e unicidade), por isso depois dela, e so quando ela
    # nao achou erro. Ele sai do e-mail e fica pendente; o e-mail e o campo do
    # formulario sincronizado com ele voltam ao endereco em vigor.
    #
    # after_validation, e nao before_save: o formulario preenchido e
    # belongs_to, gravado antes dos before_save da candidatura, e o campo que
    # voltasse ali nao seria gravado.
    def hold_email_change_for_confirmation
      return unless email_change_needs_confirmation && errors.empty?
      return unless persisted? && email_address_changed?
      # Sem endereco em vigor nao ha caixa a proteger, nem para onde voltar.
      return if email_in_database.blank?

      @email_change_token = SecureRandom.urlsafe_base64(32)
      self.pending_email = email
      self.email_change_digest = self.class.email_change_digest_of(@email_change_token)
      self.email_change_sent_at = Time.current
      self.email = email_in_database
      filled_form.sync_fields_before(self)
    end

    # O e-mail mudou de fato -- a troca foi confirmada, ou a equipe o corrigiu
    # pela tela interna: o pedido pendente, se havia, acabou.
    def forget_email_change_when_email_changes
      return unless persisted? && email_address_changed?

      self.pending_email = nil
      self.email_change_digest = nil
      self.email_change_sent_at = nil
    end

    def set_token
      unless self.token?
        self.token = generate_valid_token
      end
    end

    # O codigo so viaja por e-mail, para o endereco gravado na inscricao; quem
    # o apresenta leu a caixa daquele endereco. Quando o endereco muda, por
    # qualquer tela, o codigo deixa de valer e outro e gerado: quem tinha o
    # antigo tinha a caixa antiga. O identificador (os seis primeiros
    # caracteres) fica, porque e por ele que relatorios e rotulos ja citaram a
    # inscricao; muda so o resto.
    def renew_token_when_email_changes
      return unless persisted? && email_address_changed? && self.token?

      renewed = "#{identifier}#{generate_token[6..]}"
      renewed = "#{identifier}#{generate_token[6..]}" while self.class.exists?(token: renewed)
      self.token = renewed
    end
end
