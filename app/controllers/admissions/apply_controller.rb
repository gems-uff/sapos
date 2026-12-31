# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class Admissions::ApplyController < Admissions::ProcessBaseController
  before_action :find_admission_application
  before_action :check_if_process_is_open_to_edit, only: [:edit, :update]
  before_action :check_submitted_record, only: [:update]
  before_action :check_closed_form, only: [:update]

  active_scaffold :active_scaffold_workaround # Load helpers

  def show
    prepare_admission_application_fields
  end

  def edit
    prepare_admission_application_fields
  end

  def update
    was_filled = @admission_application.filled_form.is_filled
    @admission_application.assign_form(
      submitted_params,
      has_letter_forms: false,
      has_phases: false,
      has_rankings: false,
      can_edit_override: false,
      check_candidate_permission: true,
      committee_permission_user: nil
    )
    if !was_filled
      @admission_application.submission_time = Time.current
    end
    @admission_application.filled_form.is_filled = true
    # O codigo de identificacao so viaja por e-mail, para o endereco da
    # inscricao: quem o apresenta leu a caixa daquele endereco. Quando o
    # candidato muda o endereco -- pelo campo do formulario sincronizado com o
    # e-mail --, a troca fica pendente (assign_form liga
    # email_change_needs_confirmation): o e-mail e o codigo continuam os de
    # antes ate o endereco novo confirmar pelo link que segue abaixo (#752).
    if @admission_application.save
      emails = [EmailTemplate.load_template(
        was_filled ?
          "admissions/apply:edit_email_to_student" :
          "admissions/apply:email_to_student"
      ).prepare_message({
        record: @admission_application,
        admission_process: @admission_process,
        admission_apply_url: admission_apply_url(
          admission_id: @admission_process.simple_id,
          id: @admission_application.token
        )
      })]
      # O pedido de carta so fica marcado como enviado depois de entregue: o
      # que nao saiu segue no proximo envio do formulario (issue #755).
      letters = {}
      @admission_application.letter_requests.each do |letter_request|
        if letter_request.sent_email != letter_request.email
          letters[letter_request] = EmailTemplate.load_template(
            "admissions/apply:request_letter"
          ).prepare_message({
            record: @admission_application,
            admission_process: @admission_process,
            letter_request: letter_request,
            fill_letter_url: admission_letter_url(
              admission_id: @admission_process.simple_id,
              id: letter_request.access_token
            )
          })
        end
      end
      emails.concat(letters.values)
      email_change = email_change_message
      emails << email_change if email_change
      undelivered = Notifier.send_emails(notifications: emails)
      # Com o modelo desabilitado a instalacao escolheu nao mandar o pedido: a
      # carta fica marcada, como antes da #755, e nao entra no aviso de falha.
      unsent_letters = letters.filter_map do |letter_request, message|
        next letter_request unless message[:skip_message] || delivered?(message, undelivered)

        letter_request.update(sent_email: letter_request.email)
        nil
      end
      if email_change
        # O aviso de para onde o link foi; quando a mensagem nao sai, ninguem
        # tem como confirmar, e o pedido nao fica pendente.
        flash_message = token_delivery_flash(
          "admissions.apply.update.email_change_requested",
          @admission_application.pending_email, [email_change],
          undelivered: undelivered, saved: I18n.t("admissions.apply.update.#{was_filled ? "edit_notice" : "new_notice"}")
        )
        @admission_application.cancel_email_change if flash_message.key?(:alert)
      else
        flash_message = { notice: was_filled ?
          I18n.t("admissions.apply.update.edit_notice") :
          I18n.t("admissions.apply.update.new_notice") }
      end

      add_token_to_session(@admission_application.token)
      redirect_to admission_apply_path(
        admission_id: @admission_process.simple_id,
        id: @admission_application.token
      ), with_unsent_letters(flash_message, unsent_letters)
    else
      # Formulário que a validação do cliente deixou passar e o servidor
      # recusou (issue #605). O e-mail leva o motivo técnico, atributo e tipo
      # de cada erro; o que o candidato preencheu fica no log do servidor, que
      # já registra os parâmetros da requisição, junto com as mensagens.
      Rails.logger.warn(
        "Inscrição recusada no servidor: " +
        @admission_application.errors.full_messages.join("; ")
      )
      ExceptionNotifier.notify_exception(
        Exception.new("Validação javascript de seleção falhou e form com erro chegou no servidor"),
        env: request.env,
        data: {
          errors: @admission_application.errors.map do |error|
            "#{error.attribute}: #{error.type}"
          end
        }
      )
      if !was_filled
        @admission_application.submission_time = nil
      end
      @admission_application.filled_form.is_filled = was_filled
      prepare_admission_application_fields
      # O arquivo recebido neste envio continua em cache no registro, e a tela
      # o mostraria como anexado. Ele volta ao que esta gravado, e o candidato
      # e avisado para escolhe-lo de novo se algum foi descartado.
      @show_reupload_files_notice = @admission_application.discard_unsaved_uploads
      render :edit
    end
  end

  # O candidato desiste da troca de e-mail pendente, e o link enviado deixa de
  # valer. Nao depende do prazo de edicao: o pedido e que nao pode ficar de pe
  # contra a vontade de quem o fez.
  def cancel_email_change
    @admission_application.cancel_email_change
    redirect_to admission_apply_path(
      admission_id: @admission_process.simple_id,
      id: @admission_application.token
    ), notice: I18n.t("admissions.apply.cancel_email_change.notice")
  end

  private
    # O aviso de que o pedido de carta nao saiu, nomeando o recomendador: a
    # inscricao foi gravada, e o pedido segue no proximo envio do formulario.
    def with_unsent_letters(flash_message, letter_requests)
      return flash_message if letter_requests.empty?

      recommenders = letter_requests.map { |letter_request| "#{letter_request.name} (#{letter_request.email})" }
      unsent = I18n.t("admissions.apply.update.letters_not_sent",
        count: letter_requests.size, recommenders: recommenders.to_sentence)
      flash_message.merge(alert: [flash_message[:alert], unsent].compact.join(" "))
    end

    # A mensagem com o link de validacao, quando este envio pediu a troca do
    # e-mail. Vai para o endereco novo, e nao leva o codigo da inscricao.
    def email_change_message
      token = @admission_application.email_change_token
      return nil if token.blank?

      EmailTemplate.load_template(
        "admissions/apply:confirm_email_change"
      ).prepare_message({
        email: @admission_application.pending_email,
        identifier: @admission_application.identifier,
        validity_hours: Admissions::AdmissionApplication::EMAIL_CHANGE_VALIDITY.in_hours.to_i,
        admission_process: @admission_process,
        confirm_email_change_url: admission_email_change_url(id: token)
      })
    end

    # Submissão que chega sem o formulário no parâmetro record — upload
    # interrompido, duplo clique em "Modificar inscrição", envio que não veio
    # da tela. Sem isso, o params.require(:record).permit estoura e o candidato
    # recebe a página crua de erro do Rails, sem entender o que houve nem o
    # que fazer.
    def check_submitted_record
      refuse_empty_submission if !submitted_record?
    end

    def refuse_empty_submission
      redirect_to admission_apply_path(
        admission_id: @admission_process.simple_id,
        id: @admission_application.token
      ), alert: I18n.t("errors.admissions.empty_submission")
    end

    # A pagina aberta antes de a inscricao mudar de fase ainda manda o
    # formulario de inscricao, com as cartas, que deixou de estar aberto. O
    # envio e recusado, com o motivo e sem mensagem ao candidato, como na edicao
    # interna. O que nao traz nada da inscricao tambem e recusado: seguir adiante
    # anunciaria a inscricao editada sem gravar nada.
    def check_closed_form
      submitted = admission_application_params
      closed = @admission_application.closed_form_submitted?(submitted, check_candidate_permission: true)
      return if !closed && submitted.to_h.any? { |_, attributes| attributes.present? }
      return refuse_submission(I18n.t("errors.admissions.closed_form")) if closed || brings_closed_form?

      refuse_empty_submission
    end

    # Se o envio cita formulario que o candidato nao preenche agora, mesmo sem
    # campo que a pagina mandaria: o de fase, sempre, e o da inscricao, com as
    # cartas, na fase que nao o deixa editar.
    def brings_closed_form?
      forms = [:results_attributes]
      if !@admission_application.can_edit_main_form?(check_candidate_permission: true)
        forms += [:filled_form_attributes, :letter_requests_attributes]
      end
      forms.any? { |form| params[:record][form].present? }
    end

    # Nada e gravado, e volta a pagina da inscricao, com o motivo e, junto dele,
    # o que o candidato digitou, para copiar: o formulario que ele mandou nao
    # esta mais aberto para ele. A resposta sai deste mesmo pedido, sem
    # redirecionar: guardar o digitado para o pedido seguinte seria grava-lo.
    def refuse_submission(reason)
      flash.now[:alert] = reason
      @refused_submission = Admissions::RefusedSubmission.new(
        @admission_application, refused_params, refilled: false, shown: true, check_candidate_permission: true
      )
      prepare_admission_application_fields
      render :show
    end

    def find_admission_application
      @admission_application = Admissions::AdmissionApplication
        .joins(:admission_process)
        .where('
          `admission_processes`.`simple_url` = :process_id OR
          `admission_processes`.`id` = :process_id',
          process_id: params[:admission_id]
        )
        .where(token: params[:id]).first
      if @admission_application.blank?
        return redirect_to admissions_path,
          alert: I18n.t("errors.admissions.invalid_application")
      end
      @admission_process = @admission_application.admission_process
      # So abre a inscricao o navegador que apresentou o codigo recebido por
      # e-mail (AdmissionsController#find).
      if !(session[:admission_tokens] || []).include?(@admission_application.token)
        redirect_to admissions_path,
          alert: I18n.t("errors.admissions.unauthorized_application",
                        token: @admission_application.token)
      end
    end

    def check_if_process_is_open_to_edit
      if @admission_application.candidate_can_edit.blank?
        return refuse_submission(I18n.t("errors.admissions.closed_process")) if action_name == "update" && submitted_record?

        redirect_to admission_apply_path(
          admission_id: @admission_process.simple_id,
          id: @admission_application.token
        ), alert: I18n.t("errors.admissions.closed_process")
      end
    end

    def prepare_admission_application_fields
      filled_form = @admission_application.filled_form
      filled_form.prepare_missing_fields
      @admission_application.prepare_missing_letters
      filled_form.sync_fields_before(@admission_application)
    end

    # O formulario principal, quando a tela o oferece ao candidato, e sempre
    # submetido (submitted_form).
    def submitted_params
      submitted = admission_application_params
      if @admission_application.can_edit_main_form?(check_candidate_permission: true)
        submitted[:filled_form_attributes] = submitted_form(submitted[:filled_form_attributes])
      end
      submitted
    end

    # O nome e o e-mail da inscricao a tela nao oferece: eles so mudam pelo
    # campo do formulario sincronizado com cada um.
    def admission_application_params
      params.require(:record).permit(*admission_application_params_definition)
    end

    # O que volta para copiar no envio recusado: tambem o que veio em
    # formulario de fase, que so se le, e sem dizer de que formulario ou campo e
    # (RefusedSubmission).
    def refused_params
      params.require(:record).permit(
        *admission_application_params_definition,
        results_attributes: [
          :id, :mode, :admission_phase_id,
          filled_form_attributes:
            Admissions::FilledFormsController.filled_form_params_definition
        ]
      )
    end

    def admission_application_params_definition
      [
        filled_form_attributes:
          Admissions::FilledFormsController.filled_form_params_definition,
        letter_requests_attributes: [
          :id, :email, :name, :telephone,
          :_destroy
        ]
      ]
    end
end
