# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class StudentEnrollmentController < ApplicationController
  helper :course_classes
  authorize_resource class: false

  def show
    return unless _valid_enrollment.nil?

    @partials = [["student_enrollment/show_info", { enrollment: @enrollment }]]

    if @enrollment.dismissal.blank?
      existing_partial(
        "student_enrollment/show_enroll",
        :semester,
        ClassSchedule.find_by(ClassSchedule.arel_enroll_open?)
      ) do |semester|
        enrollment_request = EnrollmentRequest.find_or_initialize_by(
          enrollment: @enrollment,
          year: semester.year,
          semester: semester.semester
        )
        { enrollment_request: enrollment_request }
      end
    end

    existing_partial(
      "student_enrollment/show_dismissal", :dismissal, @enrollment.dismissal,
      enrollment: @enrollment,
      thesis_defense_committee_professors:
        @enrollment.thesis_defense_committee_professors
    )
    existing_partial(
      "student_enrollment/show_class_enrollments",
      :class_enrollments, @enrollment.class_enrollments
    )
    existing_partial(
      "student_enrollment/show_advisements",
      :advisements, @enrollment.advisements
    )
    existing_partial(
      "student_enrollment/show_phases",
      :phase_completions, @enrollment.completed_or_active_phase_completions
    )
    existing_partial(
      "student_enrollment/show_deferrals", :deferrals, @enrollment.deferrals
    )
    existing_partial(
      "student_enrollment/show_holds", :holds, @enrollment.enrollment_holds
    )
    existing_partial(
      "student_enrollment/show_scholarships",
      :scholarship_durations, @enrollment.scholarship_durations
    )
    existing_partial(
      "student_enrollment/show_documents",
      :documents, @enrollment, allowed_assertions: Assertion.student_allowed
    )

    render :show
  end

  def enroll
    return unless _prepare_enroll(false).nil?
    render :enroll
  end

  def save_enroll
    return unless _prepare_enroll(true).nil?
    if enrollment_request_params[:delete_request] == "1"
      return if delete_enrollment_request_and_redirect
    else
      return if save_enrollment_request_and_redirect
    end
    render :enroll
  end

  private
    def _valid_enrollment
      @enrollment = Enrollment.find(params[:id])
      raise CanCan::AccessDenied.new if @enrollment.blank?
      raise CanCan::AccessDenied.new if @enrollment.student.user != current_user
      raise CanCan::AccessDenied.new if !@enrollment.enrollment_status.user
      nil
    end

    def _redirect_semester(check_time)
      redirect = _valid_enrollment
      return redirect unless redirect.nil?
      if @enrollment.dismissal.present?
        return redirect_to student_enrollment_path(@enrollment.id),
          alert: I18n.t(
            "student_enrollment.alert.dismissed_enrollment",
            enrollment: params[:id]
          )
      end
      @semester = ClassSchedule.find_by(
        ClassSchedule.arel_table[:year].eq(params[:year])
        .and(ClassSchedule.arel_table[:semester].eq(params[:semester]))
      )
      if @semester.nil?
        # Semestre sem calendário cadastrado é percurso legítimo — o aluno
        # chegou antes de a coordenação abrir o período. Acusá-lo de tentativa
        # de acesso indevido, como o AccessDenied fazia, é falso e assusta.
        return redirect_to student_enrollment_path(@enrollment.id),
          alert: I18n.t(
            "student_enrollment.alert.unavailable_semester",
            year: params[:year],
            semester: params[:semester]
          )
      end
      if check_time && ! @semester.enroll_open?
        return redirect_to student_enrollment_path(@enrollment.id),
          alert: I18n.t(
            "student_enrollment.alert.closed_enrollment",
            year: params[:year],
            semester: params[:semester]
          )
      end
      nil
    end

    def _prepare_enroll(check_time)
      redirect = _redirect_semester(check_time)
      return redirect unless redirect.nil?
      @available_classes = CourseClass.where(
        year: @semester.year,
        semester: @semester.semester,
      ).includes(:allocations)
      .includes(course: [ :course_type ])
      .includes(:professor)
      @on_demand = Course.includes(:course_type)
        .where(course_types: { on_demand: true })
      @advisement_authorizations = Professor
        .joins(:advisement_authorizations)
        .merge(AdvisementAuthorization.on_date(Date.current))
        .order(:name).distinct
      @enrollment_request = EnrollmentRequest.find_or_initialize_by(
        enrollment: @enrollment,
        year: @semester.year,
        semester: @semester.semester
      )
      @approved_courses = Course.joins(:course_type)
        .joins(course_classes: [ :class_enrollments ])
        .where(course_types: { allow_multiple_classes: false })
        .where(class_enrollments: {
          situation: ClassEnrollment::APPROVED,
          enrollment: @enrollment
        }).ids

      if @enrollment_request.persisted?
        @last_read = @enrollment_request.last_student_read_time
        @enrollment_request.student_view_at = Time.current
        @enrollment_request.save
      end
      nil
    end

    def enrollment_request_params
      params.require(:enrollment_request).permit(
        :delete_request, :message, course_class_ids: [],
        course_ids: [:selected, :professor]
      )
    end

    def existing_partial(partial, attribute, association, others = {})
      return if association.blank?

      extra = yield association if block_given?
      extra ||= {}
      @partials << [
        partial,
        { attribute => association }.merge(others).merge(extra)
      ]
    end

    def delete_enrollment_request_and_redirect
      is_requesting = @enrollment_request.has_effected_class_enrollment?
      if @enrollment_request.destroy_request(@semester)
        attributes = { record: @enrollment_request, requesting: is_requesting }
        emails = [
          EmailTemplate.load_template(
            "student_enrollments:removal_email_to_student"
          ).prepare_message(attributes)
        ]
        @enrollment_request.enrollment.advisements.each do |advisement|
          emails << EmailTemplate.load_template(
            "student_enrollments:removal_email_to_advisor"
          ).prepare_message(attributes.merge({ advisement: advisement }))
        end
        Notifier.send_emails(notifications: emails)
        return redirect_to student_enrollment_path(@enrollment.id), notice: (
          is_requesting ?
            I18n.t("student_enrollment.notice.removal_requested") :
            I18n.t("student_enrollment.notice.request_removed")
        )
      end
      false
    end

    def save_enrollment_request_and_redirect
      # A tela sempre submete o textarea, ainda que vazio, mas o método não deve
      # depender disso: sem a chave, o `message.empty?` mais abaixo estourava.
      message = enrollment_request_params[:message].to_s
      request_change = @enrollment_request.assign_course_class_ids(
        prepare_course_class_ids, @semester
      )
      changed = request_change[:new_removal_requests].any? ||
        request_change[:new_insertion_requests].any? ||
        request_change[:remove_removal_requests].any? ||
        request_change[:remove_insertion_requests].any?
      changed ||= message.present?
      if changed
        @comment = @enrollment_request.enrollment_request_comments.build(
          message: message, user: current_user
        ) unless message.empty?
        @enrollment_request.student_change!
      end
      if @enrollment_request.save_request
        notify_enrollment_request_change(
          @enrollment_request, request_change, message, current_user
        ) if changed
        return redirect_to student_enrollment_path(@enrollment.id),
          notice: I18n.t("student_enrollment.notice.request_saved")
      end
      if ! @comment.nil? && ! @comment.persisted?
        @enrollment_request.enrollment_request_comments.delete(@comment)
      end
      false
    rescue ValidationException => e
      # A recusa redesenha a página (render :enroll), sem redirecionar:
      # flash.now, para o alerta não reaparecer na página seguinte.
      flash.now.alert = e.message
      false
    end

    def find_or_create_course_class_in_this_semester(course_id, professor_id)
      attributes = {
        course_id: course_id, professor_id: professor_id,
        year: @semester.year, semester: @semester.semester
      }
      course_class = CourseClass.find_by(attributes)
      return course_class if course_class.present?

      course = Course.find(course_id)
      if course.present?
        course_class = CourseClass.create(
          attributes.merge({ name: course.name })
        )
      end
      course_class
    end

    # O pedido só leva o que a tela ofereceu: a oferta é a mesma tabela que a
    # view desenha, montada pelo mesmo prepare_class_schedule_table. Turma já
    # presente no pedido continua aceita, ainda que tenha saído da grade. Tudo
    # é conferido antes de criar a primeira turma sob demanda, para que o
    # pedido recusado pela oferta não deixe turma para trás. A recusa do
    # modelo, que vem depois da criação, ainda deixa (#375).
    #
    # O id da turma é lido como o banco o lê: "012", "12abc" e o 12 do JSON são
    # a turma 12, que sem isso entraria mais de uma vez no pedido.
    #
    # A disciplina sob demanda aparece uma vez, com o id como a página o
    # escreve. O pedido que foge disso é recusado inteiro: não há como saber
    # qual professor o aluno quis.
    def prepare_course_class_ids
      course_class_ids = (enrollment_request_params[:course_class_ids] || [])
        .compact_blank.map { |id| id.to_s.to_i.to_s }
      on_demand_course_ids = enrollment_request_params[:course_ids] || []

      course_class_ids.each do |course_class_id|
        raise_not_offered unless class_offered?(course_class_id)
      end
      raise_not_offered unless on_demand_ids_canonical?

      on_demand = on_demand_course_ids.to_h.filter_map do |course_id, data|
        next if data[:selected] != "1"
        raise ValidationException.new I18n.t(
          "student_enrollment.enroll.errors.select_on_demand_professor",
          course: Course.find(course_id.to_i).name
        ) if data[:professor].blank?

        pair = [course_id.to_i, data[:professor].to_i]
        raise_not_offered unless on_demand_offered?(*pair)
        pair
      end
      raise_not_offered if on_demand_repeated?(on_demand, course_class_ids)

      on_demand.each do |course_id, professor_id|
        course_class = find_or_create_course_class_in_this_semester(
          course_id, professor_id
        )
        course_class_ids << course_class.id.to_s if course_class.present?
      end
      (course_class_ids + hidden_insertion_class_ids).uniq
    end

    # Turma que a página não desenha (marcada "Não aparecer no QH", como a
    # turma cancelada) não vem no envio, e o modelo leria a ausência como
    # desmarcar: a adição solicitada sumiria, a efetivada viraria remoção, e
    # com a remoção fechada o aluno não gravaria mais nada. O pedido de adição
    # dessas turmas volta à lista; o de remoção não precisa, porque fora da
    # lista ele já fica como está. Volta intocado: o aluno não o vê nem o
    # desmarca, então ele não é revalidado (out_of_page), para que o pedido
    # que deixou de valer não barre toda gravação.
    def hidden_insertion_class_ids
      @enrollment_request.class_enrollment_requests.filter_map do |cer|
        next if cer.action != ClassEnrollmentRequest::INSERT
        next if offered[:class_ids].include?(cer.course_class_id.to_s)
        next if offered[:professors].key?(cer.course_class.course_id)
        cer.out_of_page = true
        cer.course_class_id.to_s
      end
    end

    # A linha sob demanda que a página não desenha (adição fechada, disciplina
    # já aprovada) não oferece professor: aceitá-la criaria a turma antes de o
    # modelo recusar o pedido. O pedido de turma da grade não cria nada, e
    # a recusa dele fica com o modelo.
    def offered
      @offered ||= begin
        table = helpers.prepare_class_schedule_table(
          @available_classes, @on_demand, @advisement_authorizations
        )
        offer = { class_ids: Set.new, professors: {} }
        table[:data].each do |row|
          if row[0][:on_demand]
            next unless on_demand_row_drawn?(row)
            offer[:professors][row[0][:course_id]] =
              row[0][:professors].map(&:id)
          else
            offer[:class_ids] << row[0][:id].to_s
          end
        end
        offer
      end
    end

    def on_demand_row_drawn?(row)
      helpers.display_class_schedule_table_row?(
        @semester, @approved_courses, row,
        helpers.find_class_enrollment_request_for_class_schedule_table_row(
          @enrollment_request, row
        )
      )
    end

    # A turma sob demanda não vira linha da grade: ela entra pela linha da
    # disciplina, e o professor dela, pelo seletor. Mesmo assim ela chega como
    # turma quando a página volta de uma gravação que o modelo recusou depois
    # de criá-la; vale se o professor está no seletor da disciplina.
    def class_offered?(course_class_id)
      return true if offered[:class_ids].include?(course_class_id.to_s)
      return true if already_requested?(course_class_id)

      course_class = CourseClass.find_by(
        id: course_class_id, year: @semester.year, semester: @semester.semester
      )
      course_class.present? && offered[:professors]
        .fetch(course_class.course_id, []).include?(course_class.professor_id)
    end

    def already_requested?(course_class_id)
      @enrollment_request.class_enrollment_requests.any? do |cer|
        cer.course_class_id.to_s == course_class_id.to_s
      end
    end

    def on_demand_offered?(course_id, professor_id)
      return true if offered[:professors].fetch(course_id, [])
        .include?(professor_id)

      course_class = CourseClass.find_by(
        course_id: course_id, professor_id: professor_id,
        year: @semester.year, semester: @semester.semester
      )
      course_class.present? && already_requested?(course_class.id)
    end

    # Lê o que chegou, e não o que o permit deixou passar: ele descarta calado
    # a linha cujo id não é número, e o resto do pedido seria gravado sem ela.
    # Em lista, a linha chega sem o id da disciplina.
    def on_demand_ids_canonical?
      course_ids = params[:enrollment_request][:course_ids]
      return course_ids.none?(ActionController::Parameters) if course_ids.is_a?(Array)

      ids = course_ids.try(:keys) || []
      ids.all? { |id| id == id.to_i.to_s }
    end

    # A disciplina chega pela linha dela ou como turma já aberta.
    def on_demand_repeated?(on_demand, course_class_ids)
      course_ids = on_demand.map(&:first) + CourseClass
        .joins(course: :course_type)
        .where(id: course_class_ids, course_types: { on_demand: true })
        .pluck(:course_id)
      course_ids.uniq.size < course_ids.size
    end

    def raise_not_offered
      raise ValidationException.new I18n.t(
        "student_enrollment.enroll.errors.not_offered"
      )
    end

    def notify_enrollment_request_change(
      enrollment_request, request_change, message, user
    )
      attributes = {
        record: enrollment_request,
        message: message,
        user: user
      }.merge(request_change)
      emails = [
        EmailTemplate.load_template(
          "student_enrollments:email_to_student"
        ).prepare_message(attributes)
      ]
      enrollment_request.enrollment.advisements.each do |advisement|
        emails << EmailTemplate.load_template(
          "student_enrollments:email_to_advisor"
        ).prepare_message(attributes.merge({ advisement: advisement }))
      end
      Notifier.send_emails(notifications: emails)
    end
end


class ValidationException < StandardError
end
