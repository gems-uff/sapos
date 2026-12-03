# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class Admissions::AdmissionReportGroupCourseHistory < Admissions::AdmissionReportGroupBase
  def prepare_config
    return if @config.hide_empty_sections && cells.values.none?(&:present?)
    @sections << {
      title: Admissions::AdmissionReportGroup::COURSE_HISTORY,
      columns: [{ header: course_history_header, mode: :course_history }]
    }
  end

  def application_sections(application, &block)
    return if @sections.empty?
    section = @sections[0]
    value = cells[application]
    section[:application_columns] = section[:columns].map do |column|
      { column:, value: }
    end
  end

  private
    def course_history_header
      I18n.t("activerecord.attributes.admissions/admission_report_group.course_history_columns.courses")
    end

    def cells
      @cells ||= build_cells
    end

    def build_cells
      matcher = Admissions::StudentMatcher.new
      typed_cpfs = typed_cpfs_by_filled_form
      ids_by_application = {}.compare_by_identity
      @applications.each do |application|
        ids_by_application[application] = (
          matcher.ids_by_cpf(typed_cpfs[application.filled_form_id]) +
          matcher.ids_by_email(application.email)
        ).uniq
      end
      by_student = Hash.new { |hash, key| hash[key] = [] }
      all_ids = ids_by_application.values.flatten.uniq
      if all_ids.present?
        ClassEnrollment
          .where(enrollments: { student_id: all_ids })
          .eager_load(:enrollment, course_class: { course: :course_type })
          .unscope(:order)
          .each { |ce| by_student[ce.enrollment.student_id] << ce }
      end

      result = {}.compare_by_identity
      ids_by_application.each do |application, ids|
        result[application] = format_value(ids.flat_map { |id| by_student[id] })
      end
      result
    end

    def typed_cpfs_by_filled_form
      Admissions::FilledFormField
        .includes(:form_field)
        .where(
          filled_form_id: @applications.map(&:filled_form_id),
          form_field: { field_type: Admissions::FormField::STUDENT_FIELD }
        )
        .order(:id)
        .each_with_object({}) do |filled_field, result|
          next unless filled_field.form_field.config_hash["field"] == "cpf"
          result[filled_field.filled_form_id] ||= filled_field.value
        end
    end

    def format_value(class_enrollments)
      return "" if class_enrollments.blank?
      sorted = class_enrollments.sort_by do |ce|
        cc = ce.course_class
        [-cc.year, -cc.semester.to_i, cc.course.name.to_s.downcase, cc.name_with_class.to_s.downcase]
      end
      sorted.map do |ce|
        cc = ce.course_class
        "#{cc.name_with_class} (#{cc.year}/#{cc.semester}): #{format_grade(ce)}"
      end.join("; ")
    end

    def format_grade(class_enrollment)
      return class_enrollment.situation unless class_enrollment.course_has_grade
      grade = class_enrollment.grade_to_view
      grade.nil? ? "-" : grade.to_s.tr(".", ",")
    end
end
