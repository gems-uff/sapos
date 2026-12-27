# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A mensagem de conta (devise:*) vai ao endereco da propria conta, qualquer que
# seja o destinatario do modelo gravado na tela Templates de Email: o link dela
# da acesso a conta, ou avisa o dono do que mudou. Do modelo valem o assunto, o
# corpo e a habilitacao. Os outros modelos seguem o destinatario gravado.
RSpec.describe "Destinatario das mensagens de conta", type: :request do
  let(:senha) { "A1b2c3d4!" }
  let(:senha_nova) { "N9v8b7c6!" }
  let(:conta) { "adm@destinatario.test" }
  let(:outro) { "coord@destinatario.test" }

  before(:each) do
    @papel_adm = FactoryBot.create(:role_administrador)
    @administrador = create_confirmed_user([@papel_adm], conta, "Administrador", senha)
    @coordenacao = create_confirmed_user([FactoryBot.create(:role_coordenacao)], outro, "Coordenacao", senha)
    ActionMailer::Base.deliveries.clear
  end

  after(:each) { ActionMailer::Base.deliveries.clear }

  def modelo(acao, to: outro, corpo: "Corpo do modelo", **atributos)
    EmailTemplate.create!(
      name: "devise:#{acao}", template_type: "Liquid", enabled: true,
      to: to, subject: "Assunto do modelo", body: corpo, **atributos
    )
  end

  # A unica mensagem que saiu, com quem a recebe por qualquer cabecalho.
  def mensagem
    expect(ActionMailer::Base.deliveries.size).to eq(1)
    ActionMailer::Base.deliveries.first
  end

  def quem_recebe(mail)
    [mail.to, mail.cc, mail.bcc].flat_map(&:to_a)
  end

  def token_em(mail, parametro)
    mail.body.decoded[/#{parametro}=([\w-]+)/, 1]
  end

  def pedir_recuperacao
    post user_password_path, params: { user: { email: conta } }
  end

  def trocar_email(novo)
    sign_in @administrador
    put user_registration_path, params: { user: {
      email: novo, name: "Administrador", current_password: senha
    } }
    sign_out @administrador
    expect(@administrador.reload.unconfirmed_email).to eq(novo)
  end

  describe "modelo gravado pela coordenacao na tela" do
    def gravar_na_tela(nome)
      sign_in @coordenacao
      post email_templates_path, params: { record: {
        name: nome, to: outro, subject: "Assunto do modelo",
        body: "Link: {{ edit_password_link }}", enabled: "1"
      } }
      sign_out @coordenacao
      expect(EmailTemplate.find_by(name: nome).to).to eq(outro)
    end

    it "o link de recuperacao de senha do administrador vai so ao administrador" do
      gravar_na_tela("devise:reset_password_instructions")

      pedir_recuperacao

      expect(quem_recebe(mensagem)).to eq([conta])
      expect(mensagem.subject).to eq("Assunto do modelo")
      expect(mensagem.body.decoded).to start_with("Link: http")
    end

    it "controle: o link que chega ao administrador troca a senha dele" do
      gravar_na_tela("devise:reset_password_instructions")
      pedir_recuperacao

      put user_password_path, params: { user: {
        reset_password_token: token_em(mensagem, "reset_password_token"),
        password: senha_nova, password_confirmation: senha_nova
      } }

      expect(@administrador.reload.valid_password?(senha_nova)).to be(true)
    end
  end

  it "controle: sem modelo gravado, a recuperacao vai ao dono da conta" do
    pedir_recuperacao

    expect(quem_recebe(mensagem)).to eq([conta])
    expect(token_em(mensagem, "reset_password_token")).to be_present
  end

  describe "modelo ja gravado com outro destinatario" do
    it "convite: vai ao convidado" do
      modelo("invitation_instructions", corpo: "{{ accept_invitation_link }}")

      User.invite!(email: "convidado@destinatario.test", name: "Convidado", roles: [@papel_adm])

      expect(quem_recebe(mensagem)).to eq(["convidado@destinatario.test"])
      expect(token_em(mensagem, "invitation_token")).to be_present
    end

    it "desbloqueio: vai ao dono da conta" do
      modelo("unlock_instructions", corpo: "{{ unlock_link }}")

      @administrador.lock_access!

      expect(quem_recebe(mensagem)).to eq([conta])
      expect(token_em(mensagem, "unlock_token")).to be_present
    end

    it "confirmacao da troca de e-mail: vai ao endereco novo, e o aviso ao antigo" do
      modelo("confirmation_instructions", corpo: "{{ confirmation_link }}")
      modelo("email_changed", corpo: "Aviso")

      trocar_email("novo@destinatario.test")

      confirmacao, aviso = ActionMailer::Base.deliveries.partition { |mail| token_em(mail, "confirmation_token") }
      expect(confirmacao.map { |mail| quem_recebe(mail) }).to eq([["novo@destinatario.test"]])
      expect(aviso.map { |mail| quem_recebe(mail) }).to eq([[conta]])
    end

    it "confirmacao de conta nova: vai ao endereco dela" do
      modelo("confirmation_instructions", corpo: "{{ confirmation_link }}")

      User.create!(email: "nova@destinatario.test", name: "Nova", password: senha, roles: [@papel_adm])

      expect(quem_recebe(mensagem)).to eq(["nova@destinatario.test"])
    end

    it "aviso de senha alterada: vai ao dono da conta" do
      modelo("password_change")

      @administrador.update!(password: senha_nova)

      expect(quem_recebe(mensagem)).to eq([conta])
    end

    it "nao soma destinatario ao dono da conta" do
      modelo("reset_password_instructions", to: "{{ user.email }}, #{outro}")

      pedir_recuperacao

      expect(quem_recebe(mensagem)).to eq([conta])
    end

    it "em ERB, de antes da trava: vai ao dono da conta, com o assunto e o corpo do modelo" do
      EmailTemplate.disable_erb_validation! do
        modelo("reset_password_instructions", template_type: "ERB", corpo: "Token: <%= @token %>")
      end

      pedir_recuperacao

      expect(quem_recebe(mensagem)).to eq([conta])
      expect(mensagem.subject).to eq("Assunto do modelo")
      expect(mensagem.body.decoded).to match(/\AToken: [\w-]+\z/)
    end
  end

  # A variavel e do administrador (a coordenacao nao a alcanca) e desvia todo
  # o e-mail de uma instalacao de teste.
  it "a variavel redirect_email continua desviando, e o assunto diz o endereco da conta" do
    FactoryBot.create(:custom_variable, variable: "redirect_email", value: "teste@destinatario.test")
    modelo("reset_password_instructions")

    pedir_recuperacao

    expect(quem_recebe(mensagem)).to eq(["teste@destinatario.test"])
    expect(mensagem.subject).to eq("Assunto do modelo (Originalmente para #{conta})")
  end

  it "controle: modelo de conta desabilitado continua sem enviar" do
    modelo("reset_password_instructions", enabled: false)

    pedir_recuperacao

    expect(ActionMailer::Base.deliveries).to be_empty
  end

  it "controle: modelo que nao e de conta segue o destinatario gravado" do
    EmailTemplate.create!(
      name: "advisements:email_to_advisor", template_type: "Liquid", enabled: true,
      to: outro, subject: "Orientacao", body: "Corpo"
    )

    professor = FactoryBot.create(:professor)
    matricula = FactoryBot.create(:enrollment)
    FactoryBot.create(:advisement_authorization, professor: professor, level: matricula.level)
    ActionMailer::Base.deliveries.clear

    FactoryBot.create(:advisement, professor: professor, enrollment: matricula)

    expect(quem_recebe(mensagem)).to eq([outro])
  end

  it "o formulario do modelo avisa que o destinatario nao vale nas mensagens de conta" do
    sign_in @coordenacao

    get new_email_template_path

    expect(response.body).to include(CGI.escapeHTML(I18n.t("email_template.to.description")))
  end
end
