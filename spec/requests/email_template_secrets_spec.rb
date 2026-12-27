# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# As colunas de acesso do usuario (a senha, os tokens e o rastro de login) nao
# saem no modelo de e-mail: rendem vazio, na mensagem e no NotificationLog, que
# guarda o corpo enviado.
RSpec.describe "Segredos do usuario no modelo de e-mail", type: :request do
  escondidas = %w[
    encrypted_password confirmation_token invitation_token reset_password_token unlock_token
    reset_password_sent_at remember_created_at sign_in_count current_sign_in_at last_sign_in_at
    current_sign_in_ip last_sign_in_ip failed_attempts locked_at
  ]
  entregues = %w[
    id actual_role name email unconfirmed_email created_at updated_at confirmed_at confirmation_sent_at
    invitation_accepted_at invitation_created_at invitation_sent_at invitation_limit invitations_count
    invited_by_id invited_by_type
  ]

  # Coluna nova em users reprova aqui ate alguem decidir se o modelo a recebe.
  it "toda coluna de users esta decidida, escondida ou entregue" do
    expect(escondidas + entregues).to match_array(User.column_names)
  end

  describe "mensagem do pedido de inscricao" do
    before(:each) do
      @administrador = create_confirmed_user(
        [FactoryBot.create(:role_administrador)], "adm@segredos.test", "Adm Segredos"
      )
      @coordenacao = create_confirmed_user(
        [FactoryBot.create(:role_coordenacao)], "coord@segredos.test", "Coordenacao"
      )
      matricula = FactoryBot.create(
        :enrollment, admission_date: Date.new(2019, 3, 1),
        enrollment_status: FactoryBot.create(:enrollment_status, user: true)
      )
      @pedido = FactoryBot.create(:enrollment_request, enrollment: matricula, year: 2020, semester: 1)
      FactoryBot.create(
        :class_enrollment_request, enrollment_request: @pedido,
        course_class: FactoryBot.create(:course_class, year: 2020, semester: 1),
        status: ClassEnrollmentRequest::REQUESTED
      )

      # Sem valor, a coluna renderia vazia mesmo entregue.
      @administrador.update_columns(
        confirmation_token: "segredo-confirmacao", invitation_token: "segredo-convite",
        reset_password_token: "segredo-recuperacao", unlock_token: "segredo-desbloqueio",
        reset_password_sent_at: Time.current, remember_created_at: Time.current,
        sign_in_count: 7, current_sign_in_at: Time.current, last_sign_in_at: Time.current,
        current_sign_in_ip: "192.0.2.1", last_sign_in_ip: "192.0.2.2",
        failed_attempts: 3, locked_at: 2.days.ago
      )
      expect(@administrador.reload.attributes.slice(*escondidas).values).to all(be_present)

      sign_in @coordenacao
      post email_templates_path, params: { record: {
        name: "enrollment_requests:email_to_student", to: "coord@segredos.test",
        subject: "S {{ user.encrypted_password }}", enabled: "1",
        body: (escondidas + %w[name email]).map { |coluna| "#{coluna}=[{{ user.#{coluna} }}]" }.join("\n")
      } }
      sign_out @coordenacao
      ActionMailer::Base.deliveries.clear

      login_as(@administrador, run_callbacks: false)
      put enrollment_request_path(@pedido), params: { record: {
        comment_message: "Comentario", class_enrollment_requests: { "0" => "" }
      } }
    end

    after(:each) { ActionMailer::Base.deliveries.clear }

    let(:mensagem) do
      expect(ActionMailer::Base.deliveries.map(&:to)).to eq([["coord@segredos.test"]])
      ActionMailer::Base.deliveries.first
    end

    let(:corpo) { mensagem.text_part.body.decoded }

    it "a mensagem sai sem a senha, os tokens e o rastro de login" do
      expect(corpo.scan(/^(\w+)=\[(.*?)\]/).to_h.slice(*escondidas)).to eq(escondidas.index_with(""))
      expect(mensagem.subject.strip).to eq("S")
    end

    it "o NotificationLog guarda a mensagem sem eles" do
      registro = NotificationLog.find_by!(to: "coord@segredos.test")

      expect(registro.body.scan(/^(\w+)=\[(.*?)\]/).to_h.slice(*escondidas)).to eq(escondidas.index_with(""))
    end

    it "controle: o nome e o e-mail continuam saindo" do
      expect(corpo).to include("name=[Adm Segredos]", "email=[adm@segredos.test]")
    end
  end

  describe "candidatura" do
    def render(coluna)
      candidatura = FactoryBot.build(
        :admission_application, token: "CODIGO-1", email_change_digest: "resumo-da-troca"
      )
      EmailTemplate.new(
        name: "admissions/admissions:send_token", template_type: "Liquid", enabled: true,
        to: "a@segredos.test", subject: "S", body: "[{{ record.#{coluna} }}]"
      ).prepare_message({ record: candidatura })[:body]
    end

    it "o resumo do link de troca de e-mail nao sai" do
      expect(render("email_change_digest")).to eq("[]")
    end

    it "controle: o codigo da inscricao continua saindo" do
      expect(render("token")).to eq("[CODIGO-1]")
    end
  end
end
