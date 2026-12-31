# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Represents the ClassEnrollment of a student Enrollment in a Course Class
class ClassEnrollment < ApplicationRecord
  include GradePostingGuardConcern

  has_paper_trail

  belongs_to :course_class, optional: false
  belongs_to :enrollment, optional: false

  has_one :class_enrollment_request, dependent: :nullify

  ATTENDANCE_TRUE = I18n.translate(
    "activerecord.attributes.class_enrollment.attendances.attendance_true"
  )
  ATTENDANCE_FALSE = I18n.translate(
    "activerecord.attributes.class_enrollment.attendances.attendance_false"
  )

  REGISTERED = I18n.translate(
    "activerecord.attributes.class_enrollment.situations.registered"
  )
  APPROVED = I18n.translate(
    "activerecord.attributes.class_enrollment.situations.aproved"
  )
  DISAPPROVED = I18n.translate(
    "activerecord.attributes.class_enrollment.situations.disapproved"
  )
  SITUATIONS = [REGISTERED, APPROVED, DISAPPROVED]

  # Nota digitada: inteiro e, depois da vírgula ou do ponto, uma casa decimal.
  # Zeros a mais não mudam a nota (8,50 é 8,5).
  TYPED_GRADE = /\A(?=.*\d)(\d*)(?:[,.](\d?)0*)?\z/

  validates :enrollment, presence: true
  validates :course_class, presence: true
  validates :course_class, uniqueness: { scope: :enrollment_id }
  validates :situation, presence: true, inclusion: { in: SITUATIONS }
  validate :grade_for_situation
  validate :disapproved_by_absence_for_situation
  validate :check_multiple_class_enrollment_allowed
  validate :professor_changed_only_valid_fields, if: :restricted_to_grade_fields?
  validate :check_enrollment_hold, if: :dates_affecting_hold_changed?

  after_save :notify_student_and_advisor
  after_save :class_enrollment_request_cascade
  after_destroy :set_request_status_after_destroy

  after_create :notify_professor
  after_destroy :notify_professor

  default_scope {
    joins(enrollment: :student).order("students.name").readonly(false)
  }

  def check_multiple_class_enrollment_allowed
    return if self.course_class.blank?
    other_class_enrollments = ClassEnrollment
      .joins(course_class: { course: :course_type })
      .includes(course_class: { course: :course_type })
      .where(CourseType.arel_table[:allow_multiple_classes].eq(false))
      .where(enrollment_id: self.enrollment_id)
      .where(ClassEnrollment.arel_table[:situation].not_eq(DISAPPROVED))
      .where(Course.arel_table[:id].eq(self.course_class.course_id))
      .where.not(id: self.id)
      .where.not((self.situation == DISAPPROVED) ? "1" : "0")
      .group(:enrollment_id)
      .having("count(course_id) > 0")

    return if other_class_enrollments.empty?
    self.errors.add(:course_class, :multiple_class_enrollments_not_allowed)
  end

  def to_label
    "#{self.enrollment.student.name} - #{self.course_class.name_with_class}"
  end

  def attendance_to_label
    return if self.disapproved_by_absence.nil?
    return if self.situation == REGISTERED

    self.disapproved_by_absence ? ATTENDANCE_FALSE : ATTENDANCE_TRUE
  end

  def grade_filled?
    !grade.nil?
  end

  def grade_label(show = true)
    result = ""
    if grade_not_count_in_gpr.present?
      result = "*"
    elsif !course_has_grade
      result = "--"
    else
      show = true
    end
    result = "#{(grade / 10.0).round(2)}#{result}" if show && grade.present?
    result
  end

  def course_has_grade
    self.try(:course_class).try(:course).try(:course_type).blank? || self.course_class.course.course_type.has_score
  end

  # A nota é guardada em décimos: 9,0 vira 90. O texto que não é uma nota com
  # uma casa decimal não altera a nota: fica guardado para a validação recusar e
  # para o formulário devolver o que foi digitado.
  def grade=(new_grade)
    @refused_grade = nil
    if new_grade.is_a?(String) && new_grade.present?
      # O strip deixaria o espaço não separável que vem colado de planilha.
      typed = TYPED_GRADE.match(new_grade.gsub(/\A[[:space:]]+|[[:space:]]+\z/, ""))
      return @refused_grade = new_grade if typed.nil?

      new_grade = typed[1].to_i * 10 + typed[2].to_i
    end
    super(new_grade)
  end

  def reload(*)
    @refused_grade = nil
    super
  end

  def grade_to_view
    grade.nil? ? nil : (grade / 10.0)
  end

  # O campo de texto do Rails mostra este valor no lugar do grade_to_view.
  def grade_to_view_before_type_cast
    @refused_grade || grade_to_view
  end

  def disapproved_by_absence_to_view
    self.disapproved_by_absence.nil? ? false : self.disapproved_by_absence
  end

  def should_send_email_to_professor?
    (!self.id.nil?) &&
    (
      self.will_save_change_to_grade? ||
      self.will_save_change_to_situation? ||
      self.will_save_change_to_disapproved_by_absence?
    )
  end

  def check_enrollment_hold
    if self.course_class && EnrollmentHold.hold_in_date(enrollment, self.course_class.start_date, self.course_class.end_date)
      errors.add(:enrollment, :enrollment_is_held)
    end
  end

  private
    def grade_for_situation
      if @refused_grade && course_has_grade
        self.errors.add(:grade, :grade_not_typed_with_one_decimal)
      elsif course_has_grade
        unless self.grade.blank?
          self.errors.add(:grade, :grade_gt_100) if self.grade > 100
          self.errors.add(:grade, :grade_lt_0) if self.grade < 0
        end
        minimum = CustomVariable.minimum_grade_for_approval
        case self.situation
        when REGISTERED
          self.errors.add(
            :grade, :grade_for_situation_registered
          ) if self.grade.present?
        when APPROVED
          self.errors.add(
            :grade, :grade_for_situation_aproved,
            minimum_grade_for_approval: (minimum.to_f / 10.0).to_s.tr(".", ",")
          ) if (
            self.grade.blank? || self.grade < minimum
          ) && grade_not_count_in_gpr.blank?
        when DISAPPROVED
          self.errors.add(
            :grade, :grade_for_situation_disapproved,
            minimum_grade_for_approval: (minimum.to_f / 10.0).to_s.tr(".", ",")
          ) if (
            self.grade.blank? || self.grade >= minimum
          ) && grade_not_count_in_gpr.blank?
        end
      else
        self.errors.add(
          :grade, :grade_filled_for_course_without_score
        ) if self.grade.present? || @refused_grade
      end
      self.errors.blank?
    end

    def disapproved_by_absence_for_situation
      grade_of_disapproval = CustomVariable.grade_of_disapproval_for_absence
      case self.situation
      when REGISTERED
        self.errors.add(
          :disapproved_by_absence,
          :disapproved_by_absence_for_situation_registered
        ) if self.disapproved_by_absence
      when APPROVED
        self.errors.add(
          :disapproved_by_absence,
          :disapproved_by_absence_for_situation_aproved
        ) if self.disapproved_by_absence
      when DISAPPROVED
        self.errors.add(
          :disapproved_by_absence,
          :disapproved_by_absence_for_situation_disapproved,
          grade_of_disapproval_for_absence: (
            grade_of_disapproval.to_f / 10.0
          ).to_s.tr(".", ",")
        ) if self.disapproved_by_absence &&
          course_has_grade &&
          @refused_grade.nil? &&
          grade_of_disapproval.present? &&
          ((self.grade.blank?) || (self.grade > grade_of_disapproval))
      end
      self.errors.blank?
    end

    def notify_student_and_advisor
      new_record = id_changed? || id_previously_changed?
      return if new_record
      return if !(
        saved_change_to_grade? ||
        saved_change_to_situation? ||
        saved_change_to_disapproved_by_absence?
      )
      emails = [
        EmailTemplate.load_template(
          "class_enrollments:email_to_student"
        ).prepare_message({
          record: self
        })
      ]
      enrollment.advisements.each do |advisement|
        emails << EmailTemplate.load_template(
          "class_enrollments:email_to_advisor"
        ).prepare_message({
          record: self,
          advisement: advisement
        })
      end
      Notifier.send_emails(notifications: emails)
    end

    def notify_professor
      return if self.course_class.blank? || self.course_class.professor.blank?
      class_schedule = ClassSchedule.find_by(year: self.course_class.year, semester: self.course_class.semester)
      return if class_schedule.blank?
      return unless class_schedule.adjust_enroll_insert_open? || class_schedule.adjust_enroll_remove_open?
      emails = [
        EmailTemplate.load_template(
          "class_enrollments:email_to_professor_enrollment"
        ).prepare_message({
          record: self,
          destroyed: self.destroyed?
        })
      ]
      Notifier.send_emails(notifications: emails)
    end

    def professor_changed_only_valid_fields
      # A observacao fica de fora: e anotacao da secretaria, e consulta a
      # usa como marca (#797).
      campos_modificaveis = [
        "grade", "situation", "disapproved_by_absence"
      ]
      campos_modificados  = self.changed

      campos_modificados.each do |campo_modificado|
        next if campos_modificaveis.include?(campo_modificado)
        next if (campo_modificado == "justification_grade_not_count_in_gpr") &&
          (justification_grade_not_count_in_gpr_change == ["", nil])

        errors.add(:base, I18n.t(:changes_to_disallowed_fields))
        break
      end
    end

    def set_request_status_after_destroy
      request = self.class_enrollment_request
      unless request.blank?
        request.class_enrollment = nil
        request.status = ClassEnrollmentRequest::INVALID if
          request.action == ClassEnrollmentRequest::INSERT
        request.status = ClassEnrollmentRequest::EFFECTED if
          request.action == ClassEnrollmentRequest::REMOVE
        request.save
      end
    end

    def class_enrollment_request_cascade
      if saved_change_to_attribute?(:course_class_id)
        request = self.class_enrollment_request
        unless request.blank?
          request.course_class = self.course_class
          request.save
        end
      end
      if saved_change_to_attribute?(:enrollment_id)
        request = self.class_enrollment_request
        changed_enrollment = (
          request.present? &&
          request.enrollment_request.enrollment != self.enrollment
        )
        if changed_enrollment
          request.class_enrollment = nil
          request.status = ClassEnrollmentRequest::REQUESTED
          request.save
        end
      end
    end

    def dates_affecting_hold_changed?
      new_record? || course_class_id_changed? || enrollment_id_changed? ||
        course_class&.year_changed? || course_class&.semester_changed?
    end

    delegate :can?, :cannot?, to: :ability

    def ability
      @ability ||= Ability.new(current_user)
    end
end
