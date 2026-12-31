# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# A entrada do candidato na inscrição, pelos mesmos passos da tela: ele a começa
# na página do edital, com nome e e-mail, e a abre com o e-mail e o código que
# recebe. Só o navegador que apresentou o código abre a inscrição. O código que
# o candidato leria na mensagem sai aqui do banco: quem cobra a mensagem é o
# application_code_ownership_spec.rb.
module AdmissionsCandidateAccess
  module Request
    # browser: a sessão de open_session, quando o exemplo tem mais de um
    # navegador.
    def enter_application(application, browser: self)
      browser.post find_admissions_path, params: {
        admissions_admission_application: { email: application.email, token: application.token },
      }
    end

    # Começa a inscrição e entra nela. Devolve a inscrição, ainda não enviada.
    def start_application(process, name: "Candidata", email: "candidata@example.com", browser: self)
      browser.post admission_path(process.simple_id), params: {
        admissions_admission_application: { name: name, email: email },
      }
      application = Admissions::AdmissionApplication.where(admission_process: process, email: email).order(:id).last
      raise "inscrição de #{email} não foi criada" if application.nil?

      enter_application(application, browser: browser)
      application
    end

    # Abre o formulário em branco de uma inscrição que começa agora.
    def open_application_form(process, params: {}, **person)
      application = start_application(process, **person)
      get edit_admission_apply_path(admission_id: process.simple_id, id: application.token), params: params
      application
    end

    # Primeiro envio do formulário: começa a inscrição e manda o resto dos
    # argumentos como `record`. O id do formulário preenchido entra aqui.
    def submit_application(process, name: "Candidata", email: "candidata@example.com", **record)
      application = start_application(process, name: name, email: email)
      record = record.deep_merge(filled_form_attributes: { id: application.filled_form_id })
      put admission_apply_path(admission_id: process.simple_id, id: application.token), params: { record: record }
      application.reload
    end
  end

  module Feature
    # Entra na inscrição pelo formulário de recuperação da lista de editais, que
    # abre com o e-mail preenchido e vale também para o edital que já fechou as
    # inscrições.
    def enter_application(application)
      visit admissions_path(email: application.email)
      find(".token-field").set(application.token)
      find("#recover").click
      expect(page).to have_no_css("#recover")
    end

    # Abre o formulário em branco de uma inscrição recém-começada no edital.
    def visit_application_form(process, name: "Candidata", email: "candidata-#{SecureRandom.hex(4)}@example.com")
      application = Admissions::AdmissionApplication.create!(
        admission_process: process, name: name, email: email,
        filled_form: Admissions::FilledForm.new(is_filled: false, form_template: process.form_template)
      )
      enter_application(application)
      application
    end

    # Abre o formulário de uma inscrição já enviada, para modificá-la.
    def visit_application_edit(application)
      enter_application(application)
      visit edit_admission_apply_path(admission_id: application.admission_process.simple_id, id: application.token)
    end
  end
end

RSpec.configure do |config|
  config.include AdmissionsCandidateAccess::Request, type: :request
  config.include AdmissionsCandidateAccess::Feature, type: :feature
end
