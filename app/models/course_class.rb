# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Represents a Class instance of a Course taught by a Professor at a given semester
class CourseClass < ApplicationRecord
  include GradePostingGuardConcern

  has_paper_trail

  belongs_to :course, optional: false
  has_many :class_enrollments, dependent: :destroy,
    before_remove: :keep_class_enrollment_when_posting_grades
  has_many :course_class_professors, dependent: :destroy
  has_many :professors, through: :course_class_professors,
    dependent: :destroy,
    before_add: :mark_professors_changed,
    before_remove: :mark_professors_changed

  has_many :class_enrollment_requests, dependent: :destroy
  has_many :allocations, dependent: :destroy
  has_many :enrollments, through: :class_enrollments
  has_many :enrollment_requests, through: :class_enrollment_requests

  validates :course, presence: true
  validates :year, presence: true
  validates :semester,
    presence: true,
    inclusion: { in: YearSemester::SEMESTERS }
  validate :professor_changed_only_valid_fields, if: :restricted_to_grade_fields_now_or_before?

  validate :must_have_at_least_one_professor

  attr_reader :changed_from_course_class
  before_save :set_changed_from_course_class

  def set_changed_from_course_class
    @changed_from_course_class = true
  end

  def to_label
    "#{name_with_class} - #{year}/#{semester}"
  end

  def semester_label
    "#{year}.#{semester}"
  end

  def label_for_email_subject
    "#{self.course.name} - #{year}/#{semester}"
  end

  def label_with_course
    name_l = self.name.blank? ? "" : " (#{self.name})"
    "#{self.course.name}#{name_l} - #{year}/#{semester}"
  end

  def start_date
    ys = YearSemester.new(year: year, semester: semester)
    ys.semester_begin
  end

  def end_date
    ys = YearSemester.new(year: year, semester: semester)
    ys.semester_end
  end

  def class_enrollments_count
    self.class_enrollments.count
  end

  def professors_names
    self.professors.map(&:name).join(", ")
  end

  def professors_emails
    self.professors.map(&:email).compact_blank.join(", ")
  end

  def professors_ids
    self.professors.map(&:id)
  end

  def professors_elements
    self.professors.to_a
  end


  def name_with_class
    append_obs_schedule = ""
    if self.obs_schedule.present? && (self.obs_schedule.strip != "")
      append_obs_schedule = " - #{self.obs_schedule.strip}"
    end
    return "#{course.name}#{append_obs_schedule}" if
      name.blank? ||
      course.course_type.blank? ||
      !course.course_type.show_class_name
    "#{course.name} (#{name})#{append_obs_schedule}"
  end

  def name_with_class_formated_to_reports
    name_with_class.gsub("<", "&lt;")
  end

  def self.pendency_condition(user = nil)
    user ||= current_user
    return ["0 = -1"] if user.blank?
    return ["0 = -1"] if user.cannot?(:read_pendencies, CourseClass)

    semester = ClassSchedule.find_by(year: YearSemester.current.year, semester: YearSemester.current.semester)

    if semester && semester.show_period_end?
      course_type_arel = CourseType.arel_table.dup
      course_arel = Course.arel_table.dup
      course_class_arel = CourseClass.arel_table.dup
      class_enrollment_arel = ClassEnrollment.arel_table.dup

      query = course_type_arel
      .join(course_arel)
      .on(course_type_arel[:id].eq(course_arel[:course_type_id]))
      .join(course_class_arel)
      .on(course_arel[:id].eq(course_class_arel[:course_id]))
      .join(class_enrollment_arel)
      .on(course_class_arel[:id].eq(class_enrollment_arel[:course_class_id]))
      .where(class_enrollment_arel[:situation].eq(ClassEnrollment::REGISTERED)
      .and(course_class_arel[:year].eq(YearSemester.current.year))
      .and(course_class_arel[:semester].eq(YearSemester.current.semester))
      .and(course_type_arel[:schedulable].eq(true)))

      if user.professor.present?
        course_class_professors_arel = CourseClassProfessor.arel_table.dup
        query = query.join(course_class_professors_arel)
        .on(course_class_arel[:id].eq(course_class_professors_arel[:course_class_id]))
        .where(course_class_professors_arel[:professor_id].eq(user.professor.id))
      end

      return [course_class_arel[:id].in(query.project(course_class_arel[:id])).to_sql]
    end
    ["0 = -1"]
  end

  private
    def professor_changed_only_valid_fields
      campos_modificaveis = []
      campos_modificados  = self.changed

      if professors_association_changed?
        campos_modificados = campos_modificados + ["professors"]
      end

      campos_modificados.each do |campo_modificado|
        if !campos_modificaveis.include?(campo_modificado)
          errors.add(:base, :changes_to_disallowed_fields)
        end
      end
      errors.add(:base, :class_enrollment_removal_not_allowed) if @class_enrollment_removal_refused
    end

    # O subformulario grava a associacao inteira: a inscricao que nao vem no
    # envio sai da turma e, com dependent: :destroy, e apagada na hora, com o
    # aviso de remocao ao professor. Quem so lanca nota nao apaga inscricao: a
    # recusa vem antes da remocao, e o active_scaffold a trata como associacao
    # que nao pode ser gravada (RecordNotSaved), sem gravar o resto do envio.
    # A inscricao que entrou na turma depois de o formulario ser aberto cai
    # aqui tambem: ela nao vem no envio, e o professor recarrega a pagina.
    #
    # O erro e reposto pela validacao a cada vez que ela roda: o controller
    # chama valid? antes de gravar, e isso apagaria um erro posto so aqui.
    def keep_class_enrollment_when_posting_grades(_class_enrollment)
      return unless restricted_to_grade_fields?

      @class_enrollment_removal_refused = true
      raise ActiveRecord::RecordNotSaved.new(
        I18n.t("activerecord.errors.models.course_class.class_enrollment_removal_not_allowed"), self
      )
    end

    def professors_association_changed?
      @professors_association_changed == true
    end

    def mark_professors_changed(*)
      unless instance_variable_defined?(:@restricted_before_professor_change)
        @restricted_before_professor_change = restricted_to_grade_fields?
      end
      @professors_association_changed = true
    end

    def restricted_to_grade_fields_now_or_before?
      restricted_to_grade_fields? || @restricted_before_professor_change
    end

    def must_have_at_least_one_professor
      errors.add(:professors, :blank) if professors.empty?
    end

    delegate :can?, :cannot?, to: :ability

    def ability
      @ability ||= Ability.new(current_user)
    end
end
