# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Represent a EmailTemplate for notifications
class EmailTemplate < ApplicationRecord
  has_paper_trail

  @@disable_erb_validation = false
  LIQUID = record_i18n_attr("template_types.liquid")
  ERB = record_i18n_attr("template_types.erb")

  TEMPLATE_TYPES = [LIQUID, ERB]

  validates_uniqueness_of :name, allow_blank: true
  validates :body, presence: true
  validates :to, presence: true
  validates :subject, presence: true
  validates :template_type, presence: true, inclusion: { in: TEMPLATE_TYPES }, allow_blank: false
  validate :cannot_create_new_erb_template, if: -> { self.template_type == ERB }
  validate :account_template_needs_permission

  # As mensagens de conta (DeviseMailer): o corpo leva o link que dá acesso à
  # conta. Só o administrador gere os modelos delas (Ability).
  ACCOUNT_PREFIX = "devise:"

  # Os que não são de conta, o modelo sem nome inclusive.
  scope :not_account, -> {
    where("email_templates.name IS NULL OR email_templates.name NOT LIKE ?", "#{ACCOUNT_PREFIX}%")
  }

  BUILTIN_TEMPLATES = {
    "accomplishments:email_to_advisor" => {
      template_type: "Liquid",
      path: File.join("accomplishments", "mailer", "email_to_advisor.text.liquid"),
      subject: I18n.t("notifications.accomplishment.email_to_advisor.subject"),
      to: "{{ advisement.professor.email }}",
      variables: {
        record: AccomplishmentDrop,
        advisement: AdvisementDrop
      }
    },
    "accomplishments:email_to_student" => {
      template_type: "Liquid",
      path: File.join("accomplishments", "mailer", "email_to_student.text.liquid"),
      subject: I18n.t("notifications.accomplishment.email_to_student.subject"),
      to: "{{ record.enrollment.student.email }}",
      variables: {
        record: AccomplishmentDrop
      }
    },
    "admissions/admissions:recover_tokens" => {
      template_type: "Liquid",
      path: File.join("admissions", "admissions", "mailer", "recover_tokens.text.liquid"),
      subject: I18n.t("notifications.admissions.admissions.recover_tokens.subject"),
      to: "{{ email }}",
      variables: {
        email: :value,
        admission_applications: [Admissions::AdmissionApplicationDrop],
        url: :value,
      }
    },
    "admissions/admissions:send_token" => {
      template_type: "Liquid",
      path: File.join("admissions", "admissions", "mailer", "send_token.text.liquid"),
      subject: I18n.t("notifications.admissions.admissions.send_token.subject"),
      to: "{{ record.email }}",
      variables: {
        record: Admissions::AdmissionApplicationDrop,
        admission_process: Admissions::AdmissionProcessDrop,
        url: :value,
      }
    },
    "admissions/apply:email_to_student" => {
      template_type: "Liquid",
      path: File.join("admissions", "apply", "mailer", "email_to_student.text.liquid"),
      subject: I18n.t("notifications.admissions.apply.email_to_student.subject"),
      to: "{{ record.email }}",
      variables: {
        record: Admissions::AdmissionApplicationDrop,
        admission_process: Admissions::AdmissionProcessDrop,
        admission_apply_url: :value,
      }
    },
    "admissions/apply:edit_email_to_student" => {
      template_type: "Liquid",
      path: File.join("admissions", "apply", "mailer", "edit_email_to_student.text.liquid"),
      subject: I18n.t("notifications.admissions.apply.edit_email_to_student.subject"),
      to: "{{ record.email }}",
      variables: {
        record: Admissions::AdmissionApplicationDrop,
        admission_process: Admissions::AdmissionProcessDrop,
        admission_apply_url: :value,
      }
    },
    # O link de validacao da troca de e-mail (#752) vai para o endereco novo,
    # que ainda nao e o da inscricao: o modelo recebe o identificador, nao a
    # candidatura, para que o codigo de identificacao nao tenha como ir junto.
    "admissions/apply:confirm_email_change" => {
      template_type: "Liquid",
      path: File.join("admissions", "apply", "mailer", "confirm_email_change.text.liquid"),
      subject: I18n.t("notifications.admissions.apply.confirm_email_change.subject"),
      to: "{{ email }}",
      variables: {
        email: :value,
        identifier: :value,
        validity_hours: :value,
        admission_process: Admissions::AdmissionProcessDrop,
        confirm_email_change_url: :value,
      }
    },
    "admissions/apply:request_letter" => {
      template_type: "Liquid",
      path: File.join("admissions", "apply", "mailer", "request_letter.text.liquid"),
      subject: I18n.t("notifications.admissions.apply.request_letter.subject"),
      to: "{{ letter_request.email }}",
      variables: {
        record: Admissions::AdmissionApplicationDrop,
        admission_process: Admissions::AdmissionProcessDrop,
        letter_request: Admissions::LetterRequestDrop,
        fill_letter_url: :value
      }
    },
    "advisements:email_to_advisor" => {
      template_type: "Liquid",
      path: File.join("advisements", "mailer", "email_to_advisor.text.liquid"),
      subject: I18n.t("notifications.advisement.email_to_advisor.subject"),
      to: "{{ record.professor.email }}",
      variables: {
        record: AdvisementDrop
      }
    },
    "class_enrollments:email_to_advisor" => {
      template_type: "Liquid",
      path: File.join(
        "class_enrollments", "mailer", "email_to_advisor.text.liquid"
      ),
      subject: I18n.t(
        "notifications.class_enrollment.email_to_advisor.subject"
      ),
      to: "{{ advisement.professor.email }}",
      variables: {
        record: ClassEnrollmentDrop,
        advisement: AdvisementDrop
      }
    },
    "class_enrollments:email_to_professor" => {
      template_type: "Liquid",
      path: File.join(
        "class_enrollments", "mailer", "email_to_professor.text.liquid"
      ),
      subject: I18n.t(
        "notifications.class_enrollment.email_to_professor.subject"
      ),
      to: "{{ record.course_class.professor.email }}",
      variables: {
        record: ClassEnrollmentDrop
      }
    },
    "class_enrollments:email_to_professor_enrollment" => {
      template_type: "Liquid",
      path: File.join(
        "class_enrollments", "mailer", "email_to_professor_enrollment.text.liquid"
      ),
      subject: I18n.t(
        "notifications.class_enrollment.email_to_professor_enrollment.subject"
      ),
      to: "{{ record.course_class.professor.email }}",
      variables: {
        record: ClassEnrollmentDrop,
        destroyed: :value
      }
    },

    "class_enrollments:email_to_student" => {
      template_type: "Liquid",
      path: File.join(
        "class_enrollments", "mailer", "email_to_student.text.liquid"
      ),
      subject: I18n.t(
        "notifications.class_enrollment.email_to_student.subject"
      ),
      to: "{{ record.enrollment.student.email }}",
      variables: {
        record: ClassEnrollmentDrop
      }
    },
    "class_enrollment_requests:email_to_student" => {
      template_type: "Liquid",
      path: File.join(
        "class_enrollment_requests", "mailer", "email_to_student.text.liquid"
      ),
      subject: I18n.t(
        "notifications.class_enrollment_request.email_to_student.subject"
      ),
      to: "{{ record.class_enrollment.enrollment.student.email }}",
      variables: {
        record: ClassEnrollmentRequestDrop,
      }
    },
    "class_enrollment_requests:removal_email_to_student" => {
      template_type: "Liquid",
      path: File.join(
        "class_enrollment_requests", "mailer", "removal_email_to_student.text.liquid"
      ),
      subject: I18n.t(
        "notifications.class_enrollment_request.removal_email_to_student.subject"
      ),
      to: "{{ record.enrollment_request.enrollment.student.email }}",
      variables: {
        record: ClassEnrollmentRequestDrop,
      }
    },
    "course_classes:email_to_professor" => {
      template_type: "Liquid",
      path: File.join("course_classes", "mailer", "email_to_professor.text.liquid"),
      subject: I18n.t("notifications.course_class.email_to_professor.subject"),
      to: "{{ record.professor.email }}",
      variables: {
        record: CourseClassDrop
      }
    },
    "deferrals:email_to_advisor" => {
      template_type: "Liquid",
      path: File.join("deferrals", "mailer", "email_to_advisor.text.liquid"),
      subject: I18n.t("notifications.deferral.email_to_advisor.subject"),
      to: "{{ advisement.professor.email }}",
      variables: {
        record: DeferralDrop,
        advisement: AdvisementDrop
      }
    },
    "deferrals:email_to_student" => {
      template_type: "Liquid",
      path: File.join("deferrals", "mailer", "email_to_student.text.liquid"),
      subject: I18n.t("notifications.deferral.email_to_student.subject"),
      to: "{{ record.enrollment.student.email }}",
      variables: {
        record: DeferralDrop
      }
    },
    "devise:confirmation_instructions" => {
      template_type: "Liquid",
      path: File.join("devise", "mailer", "confirmation_instructions.text.liquid"),
      subject: I18n.t("devise.mailer.confirmation_instructions.subject"),
      to: "{{ user_email }}",
      variables: {
        user: UserDrop,
        confirmation_link: :value,
        user_email: :value
      }
    },
    "devise:email_changed" => {
      template_type: "Liquid",
      path: File.join("devise", "mailer", "email_changed.text.liquid"),
      subject: I18n.t("devise.mailer.email_changed.subject"),
      to: "{{ user.email }}",
      variables: {
        user: UserDrop,
        unconfirmed_email: :value
      }
    },
    "devise:invitation_instructions" => {
      template_type: "Liquid",
      path: File.join("devise", "mailer", "invitation_instructions.text.liquid"),
      subject: I18n.t("devise.mailer.invitation_instructions.subject"),
      to: "{{ user.email }}",
      variables: {
        user: UserDrop,
        accept_invitation_link: :value
      }
    },
    "devise:password_change" => {
      template_type: "Liquid",
      path: File.join("devise", "mailer", "password_change.text.liquid"),
      subject: I18n.t("devise.mailer.password_change.subject"),
      to: "{{ user.email }}",
      variables: {
        user: UserDrop,
      }
    },
    "devise:reset_password_instructions" => {
      template_type: "Liquid",
      path: File.join("devise", "mailer", "reset_password_instructions.text.liquid"),
      subject: I18n.t("devise.mailer.reset_password_instructions.subject"),
      to: "{{ user.email }}",
      variables: {
        user: UserDrop,
        edit_password_link: :value
      }
    },
    "devise:unlock_instructions" => {
      template_type: "Liquid",
      path: File.join("devise", "mailer", "unlock_instructions.text.liquid"),
      subject: I18n.t("devise.mailer.unlock_instructions.subject"),
      to: "{{ user.email }}",
      variables: {
        user: UserDrop,
        unlock_link: :value
      }
    },
    "enrollment_requests:email_to_student" => {
      template_type: "Liquid",
      path: File.join(
        "enrollment_requests", "mailer", "email_to_student.text.liquid"
      ),
      subject: I18n.t(
        "notifications.enrollment_request.email_to_student.subject"
      ),
      to: "{{ record.enrollment.student.email }}",
      variables: {
        record: EnrollmentRequestDrop,
        student_enrollment_url: :value,
        change: [ClassEnrollmentRequestDrop],
        keep: [ClassEnrollmentRequestDrop],
        message: :value,
        user: UserDrop
      }
    },
    "student_enrollments:email_to_student" => {
      template_type: "Liquid",
      path: File.join("student_enrollment", "mailer", "email_to_student.text.liquid"),
      subject: I18n.t("notifications.student_enrollment.email_to_student.subject"),
      to: "{{ record.enrollment.student.email }}",
      variables: {
        record: EnrollmentRequestDrop,
        new_insertion_requests: [ClassEnrollmentRequestDrop],
        remove_removal_requests: [ClassEnrollmentRequestDrop],
        existing_insertion_requests: [ClassEnrollmentRequestDrop],
        new_removal_requests: [ClassEnrollmentRequestDrop],
        remove_insertion_requests: [ClassEnrollmentRequestDrop],
        existing_removal_requests: [ClassEnrollmentRequestDrop],
        no_action: [ClassEnrollmentRequestDrop],
        message: :value,
        user: UserDrop,
      }
    },
    "student_enrollments:email_to_advisor" => {
      template_type: "Liquid",
      path: File.join("student_enrollment", "mailer", "email_to_advisor.text.liquid"),
      subject: I18n.t("notifications.student_enrollment.email_to_advisor.subject"),
      to: "{{ advisement.professor.email }}",
      variables: {
        record: EnrollmentRequestDrop,
        advisement: AdvisementDrop,
        new_insertion_requests: [ClassEnrollmentRequestDrop],
        remove_removal_requests: [ClassEnrollmentRequestDrop],
        existing_insertion_requests: [ClassEnrollmentRequestDrop],
        new_removal_requests: [ClassEnrollmentRequestDrop],
        remove_insertion_requests: [ClassEnrollmentRequestDrop],
        existing_removal_requests: [ClassEnrollmentRequestDrop],
        no_action: [ClassEnrollmentRequestDrop],
        message: :value,
        user: UserDrop,
      }
    },
    "student_enrollments:removal_email_to_student" => {
      template_type: "Liquid",
      path: File.join(
        "student_enrollment", "mailer", "removal_email_to_student.text.liquid"
      ),
      subject: I18n.t(
        "notifications.student_enrollment.removal_email_to_student.subject"
      ),
      to: "{{ record.enrollment.student.email }}",
      variables: {
        record: EnrollmentRequestDrop,
        requesting: :value
      }
    },
    "student_enrollments:removal_email_to_advisor" => {
      template_type: "Liquid",
      path: File.join(
        "student_enrollment", "mailer", "removal_email_to_advisor.text.liquid"
      ),
      subject: I18n.t(
        "notifications.student_enrollment.removal_email_to_advisor.subject"
      ),
      to: "{{ advisement.professor.email }}",
      variables: {
        record: EnrollmentRequestDrop,
        advisement: AdvisementDrop,
        requesting: :value
      }
    },
  }

  def self.account_name?(name)
    name.to_s.downcase.start_with?(ACCOUNT_PREFIX)
  end

  # Pelo nome novo e pelo gravado: quem não gere modelo de conta não o alcança
  # renomeando, nem para o prefixo nem para fora dele.
  def account_template?
    [name, name_in_database].any? { |value| EmailTemplate.account_name?(value) }
  end

  def self.devise_template(action)
    self.load_template("#{ACCOUNT_PREFIX}#{action}")
  end

  def self.load_template(name)
    self.saved_template(name) || self.builtin_template(name)
  end

  # O modelo de conta vale só pelo nome exato: a collation de MariaDB iguala
  # nomes que account_name? distingue (acento, caractere sem peso), e um deles,
  # que a coordenação pode gravar, ocuparia o lugar do modelo de conta.
  def self.saved_template(name)
    return self.find_by_name(name) unless self.account_name?(name)

    self.where(name: name).find { |template| template.name == name }
  end

  def self.builtin_template(name)
    template = EmailTemplate.new
    template.name = name
    builtin = BUILTIN_TEMPLATES[name]
    unless builtin.blank?
      template.template_type = builtin[:template_type]
      template.subject = builtin[:subject]
      template.to = builtin[:to]
      template.body = File.read File.join(
        Rails.root, "app", "views", builtin[:path]
      )
    end
    template
  end

  def update_mailer_headers(headers)
    unless CustomVariable.redirect_email.nil?
      headers[:subject] = headers[:subject] +
        " (Originalmente para #{headers[:to]})"
      headers[:to] = CustomVariable.redirect_email
      headers[:skip_redirect] = true
    end
    headers[:reply_to] = CustomVariable.reply_to
    headers[:skip_message] = ! self.enabled
    headers[:skip_footer] = true
  end

  # Quem decide o destinatário fora do modelo o passa em fixed[:to], e o do
  # modelo nem é lido (DeviseMailer#headers_for).
  def prepare_message(bindings, fixed = {})
    builtin = BUILTIN_TEMPLATES[self.name] || {}
    drops = builtin[:variables] || {}
    formatter = CodeEvaluator.create_formatter(bindings, self.template_type, drops)
    message = {
      to: fixed.fetch(:to) { formatter.format(self.to) },
      subject: formatter.format(self.subject),
      body: formatter.format(self.body, escape_data: :html),
      skip_footer: true
    }
    self.update_mailer_headers(message)
    message
  end

  def self.disable_erb_validation!
    @@disable_erb_validation = true
    yield
    @@disable_erb_validation = false
  end

  private
    # O Ability recusa o registro como está no banco, antes do envio; aqui ele
    # é conferido com o nome que o envio trouxe. Fora de requisição não há
    # current_user, e nada é recusado.
    def account_template_needs_permission
      return if current_user.blank? || !account_template?
      return if current_user.can?(:update, self)

      errors.add(:name, :account_template)
    end

    def cannot_create_new_erb_template
      return if @@disable_erb_validation
      email_template = self.paper_trail.previous_version
      current_to = I18n.transliterate(self.to).downcase
      current_subject = I18n.transliterate(self.subject).downcase
      current_body = I18n.transliterate(self.body).downcase
      while email_template.present?
        old_to = I18n.transliterate(email_template.to).downcase
        old_subject = I18n.transliterate(email_template.subject).downcase
        old_body = I18n.transliterate(email_template.body).downcase
        all_same_ERB = (
          current_to == old_to &&
          current_subject == old_subject &&
          current_body == old_body &&
          email_template.template_type == ERB
        )
        if all_same_ERB
          return
        end
        email_template = email_template.paper_trail.previous_version
      end
      errors.add(:body, :cannot_create_new_erb_template)
    end
end
