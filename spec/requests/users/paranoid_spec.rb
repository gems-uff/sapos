# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Os formularios de recuperacao de senha, reenvio de confirmacao e reenvio de
# desbloqueio nao podem responder diferente para e-mail cadastrado e nao
# cadastrado: a diferenca entrega quais enderecos tem conta. O que muda de um
# para o outro e so o e-mail que sai.
RSpec.describe "Respostas iguais para e-mail cadastrado e nao cadastrado", type: :request do
  SENHA_PARANOID = "A1b2c3d4!"

  before(:each) do
    @papel = FactoryBot.create(:role_desconhecido)
    @confirmado = create_confirmed_user([@papel], "confirmado@paranoid.test", "Confirmado", SENHA_PARANOID)
    @pendente = User.create!(
      email: "pendente@paranoid.test", name: "Pendente", password: SENHA_PARANOID, roles: [@papel]
    )
    @bloqueado = create_confirmed_user([@papel], "bloqueado@paranoid.test", "Bloqueado", SENHA_PARANOID)
    @bloqueado.lock_access!(send_instructions: false)
    ActionMailer::Base.deliveries.clear
  end

  # Sessao nova a cada envio, para o flash de um nao vazar para o outro.
  def enviar(caminho, email)
    reset!
    ActionMailer::Base.deliveries.clear
    post caminho, params: { user: { email: email } }
    {
      status: response.status,
      destino: response.location,
      aviso: flash[:notice],
      erros: response.body.scan(%r{<li>(.*?)</li>}m).flatten.select { |t| t.include?("encontrado") },
      emails: ActionMailer::Base.deliveries.size,
    }
  end

  def sem_emails(resposta)
    resposta.except(:emails)
  end

  def destinatarios_de(caminho, email)
    reset!
    ActionMailer::Base.deliveries.clear
    post caminho, params: { user: { email: email } }
    ActionMailer::Base.deliveries.flat_map { |m| m.to.to_a }
  end

  def com_troca_de_email_pendente
    usuario = create_confirmed_user([@papel], "troca@paranoid.test", "Troca", SENHA_PARANOID)
    usuario.update!(email: "novo-troca@paranoid.test")
    expect(usuario.reload.unconfirmed_email).to eq("novo-troca@paranoid.test")
    usuario
  end

  def mesma_resposta(caminho, cadastrado)
    com_conta = enviar(caminho, cadastrado)
    sem_conta = enviar(caminho, "nao-cadastrado@paranoid.test")
    expect(sem_conta[:status]).to eq(302)
    expect(sem_conta[:destino]).to end_with("/users/sign_in")
    expect(sem_emails(sem_conta)).to eq(sem_emails(com_conta))
  end

  describe "caso 1: todo envio recebe a mesma resposta" do
    it "caso 1, linha 1: recuperacao de conta que nao existe nao envia e-mail" do
      expect(destinatarios_de("/users/password", "nao-cadastrado@paranoid.test")).to be_empty
    end

    it "caso 1, linha 2: recuperacao de conta que existe envia as instrucoes de nova senha" do
      expect(destinatarios_de("/users/password", "confirmado@paranoid.test")).to eq(["confirmado@paranoid.test"])
      expect(ActionMailer::Base.deliveries.last.subject).to eq(I18n.t("devise.mailer.reset_password_instructions.subject"))
    end

    it "caso 1, linha 2: recuperacao de conta bloqueada tambem envia" do
      expect(destinatarios_de("/users/password", "bloqueado@paranoid.test")).to eq(["bloqueado@paranoid.test"])
    end

    it "caso 1, linha 3: confirmacao de conta que nao existe nao envia e-mail" do
      expect(destinatarios_de("/users/confirmation", "nao-cadastrado@paranoid.test")).to be_empty
    end

    it "caso 1, linha 4: confirmacao de conta ainda nao confirmada envia as instrucoes" do
      expect(destinatarios_de("/users/confirmation", "pendente@paranoid.test")).to eq(["pendente@paranoid.test"])
      expect(ActionMailer::Base.deliveries.last.subject).to eq(I18n.t("devise.mailer.confirmation_instructions.subject"))
    end

    it "caso 1, linha 5: confirmacao de conta confirmada, sem troca pendente, nao envia e-mail" do
      expect(destinatarios_de("/users/confirmation", "confirmado@paranoid.test")).to be_empty
    end

    it "caso 1, linha 6: confirmacao de conta confirmada, com troca pendente, envia ao endereco novo" do
      com_troca_de_email_pendente

      expect(destinatarios_de("/users/confirmation", "troca@paranoid.test")).to eq(["novo-troca@paranoid.test"])
    end

    it "caso 1, linha 7: desbloqueio de conta que nao existe nao envia e-mail" do
      expect(destinatarios_de("/users/unlock", "nao-cadastrado@paranoid.test")).to be_empty
    end

    it "caso 1, linha 8: desbloqueio de conta bloqueada envia as instrucoes" do
      expect(destinatarios_de("/users/unlock", "bloqueado@paranoid.test")).to eq(["bloqueado@paranoid.test"])
      expect(ActionMailer::Base.deliveries.last.subject).to eq(I18n.t("devise.mailer.unlock_instructions.subject"))
    end

    it "caso 1, linha 9: desbloqueio de conta desbloqueada nao envia e-mail" do
      expect(destinatarios_de("/users/unlock", "confirmado@paranoid.test")).to be_empty
    end

    {
      "recuperacao de senha" => ["/users/password", "confirmado@paranoid.test"],
      "reenvio de confirmacao, conta nao confirmada" => ["/users/confirmation", "pendente@paranoid.test"],
      "reenvio de confirmacao, conta confirmada" => ["/users/confirmation", "confirmado@paranoid.test"],
      "reenvio de desbloqueio, conta bloqueada" => ["/users/unlock", "bloqueado@paranoid.test"],
      "reenvio de desbloqueio, conta desbloqueada" => ["/users/unlock", "confirmado@paranoid.test"],
    }.each do |fluxo, (caminho, cadastrado)|
      it "caso 1: #{fluxo} responde igual a conta que existe e a que nao existe (302 para o login)" do
        mesma_resposta(caminho, cadastrado)
      end
    end
  end

  describe "mensagens do modo paranoico" do
    it "caso 1: mostra a mensagem da recuperacao de senha" do
      enviar("/users/password", "nao-cadastrado@paranoid.test")
      expect(flash[:notice]).to eq(I18n.t("devise.passwords.send_paranoid_instructions"))
      expect(flash[:notice]).to start_with("Caso seu e-mail exista")
    end

    it "caso 1: mostra a da confirmacao, que fala em minutos" do
      enviar("/users/confirmation", "nao-cadastrado@paranoid.test")
      expect(flash[:notice]).to eq(I18n.t("devise.confirmations.send_paranoid_instructions"))
      expect(flash[:notice]).to include("dentro de minutos")
    end

    it "caso 1: mostra a do desbloqueio, que fala em minutos" do
      enviar("/users/unlock", "nao-cadastrado@paranoid.test")
      expect(flash[:notice]).to eq(I18n.t("devise.unlocks.send_paranoid_instructions"))
      expect(flash[:notice]).to include("dentro de minutos")
    end
  end

  describe "conta bloqueada" do
    def entrar(email, senha)
      reset!
      post "/users/sign_in", params: { user: { email: email, password: senha } }
      flash[:alert]
    end

    it "caso 2: nao diz que esta bloqueada, nem com a senha certa" do
      expect(entrar("bloqueado@paranoid.test", SENHA_PARANOID)).to eq(I18n.t("devise.failure.invalid"))
      expect(entrar("bloqueado@paranoid.test", "errada")).to eq(I18n.t("devise.failure.invalid"))
    end

    it "caso 2: responde ao bloqueado como ao nao cadastrado" do
      inexistente = entrar("nao-cadastrado@paranoid.test", "errada")
      expect(entrar("bloqueado@paranoid.test", "errada")).to eq(inexistente)
    end
  end
end
