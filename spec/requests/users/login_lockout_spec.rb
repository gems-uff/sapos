# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Caso 2 do contrato: a mensagem de falha do login e sempre a mesma, a conta
# bloqueia na 10a falha seguida e desbloqueia pelo e-mail, pela troca de senha
# da recuperacao ou sozinha depois de 1 hora. Com a conta bloqueada, a senha
# certa nao tem efeito nenhum.
RSpec.describe "Login e bloqueio da conta", type: :request do
  SENHA_BLOQUEIO = "A1b2c3d4!"
  EMAIL_BLOQUEIO = "bloqueio@login.test"

  before(:each) do
    @papel = FactoryBot.create(:role_desconhecido)
    @usuario = create_confirmed_user([@papel], EMAIL_BLOQUEIO, "Bloqueio", SENHA_BLOQUEIO)
    ActionMailer::Base.deliveries.clear
  end

  def entrar(email, senha)
    post "/users/sign_in", params: { user: { email: email, password: senha } }
  end

  def falhou_sem_entrar(mensagem = I18n.t("devise.failure.invalid"))
    expect(response).not_to be_redirect
    expect(flash[:alert]).to eq(mensagem)
  end

  # A mensagem de conta nao confirmada vem do failure app, que redireciona.
  def falhou_sem_confirmar
    expect(response).to redirect_to("/users/sign_in")
    expect(flash[:alert]).to eq(I18n.t("devise.failure.unconfirmed"))
  end

  def entrou
    expect(response).to redirect_to("/")
  end

  def destinatarios
    ActionMailer::Base.deliveries.flat_map { |m| m.to.to_a }
  end

  def desbloqueios
    assunto = I18n.t("devise.mailer.unlock_instructions.subject")
    ActionMailer::Base.deliveries.select { |m| m.subject == assunto }
  end

  def bloquear
    @usuario.lock_access!(send_instructions: false)
    ActionMailer::Base.deliveries.clear
  end

  it "caso 2, linha 1: conta que nao existe falha sem e-mail de desbloqueio" do
    entrar("ninguem@login.test", SENHA_BLOQUEIO)

    falhou_sem_entrar
    expect(destinatarios).to be_empty
  end

  it "caso 2, linha 2: ate a 9a falha seguida falha sem bloquear nem enviar e-mail" do
    9.times { entrar(EMAIL_BLOQUEIO, "errada") }

    falhou_sem_entrar
    expect(@usuario.reload).not_to be_access_locked
    expect(destinatarios).to be_empty
  end

  it "caso 2, linha 3: a 10a falha seguida bloqueia a conta e envia o e-mail de desbloqueio" do
    10.times { entrar(EMAIL_BLOQUEIO, "errada") }

    falhou_sem_entrar
    expect(@usuario.reload).to be_access_locked
    expect(destinatarios).to eq([EMAIL_BLOQUEIO])
  end

  it "caso 2, linha 4: conta bloqueada com senha errada falha sem e-mail" do
    bloquear

    entrar(EMAIL_BLOQUEIO, "errada")

    falhou_sem_entrar
    expect(destinatarios).to be_empty
  end

  it "caso 2, linha 5: conta bloqueada com senha certa falha sem entrar e sem e-mail" do
    bloquear

    entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)

    falhou_sem_entrar
    expect(@usuario.reload).to be_access_locked
    expect(destinatarios).to be_empty
  end

  it "caso 2, linha 5: a senha certa repetida, mesmo passado muito tempo dentro da hora, nunca manda e-mail" do
    bloquear

    [1, 16, 59].each do |minutos|
      travel minutos.minutes do
        entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)
        falhou_sem_entrar
      end
    end

    expect(destinatarios).to be_empty
  end

  it "caso 2, linha 6: conta bloqueada ha mais de 1 hora entra com a senha certa, sem e-mail" do
    bloquear

    travel 61.minutes do
      entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)
    end

    entrou
    expect(destinatarios).to be_empty
    expect(@usuario.reload).not_to be_access_locked
  end

  it "caso 2, linha 6: ate 59 minutos depois a conta continua bloqueada" do
    bloquear

    travel 59.minutes do
      entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)
    end

    falhou_sem_entrar
  end

  it "caso 2, linha 7: conta desbloqueada com senha certa entra e as falhas zeram" do
    3.times { entrar(EMAIL_BLOQUEIO, "errada") }
    expect(@usuario.reload.failed_attempts).to eq(3)

    entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)

    entrou
    expect(@usuario.reload.failed_attempts).to eq(0)
    expect(destinatarios).to be_empty
  end

  describe "caso 2, linha 8: convidada, convite nao aceito" do
    before(:each) do
      @usuario.update_columns(invitation_token: "convite-pendente", invitation_created_at: Time.current)
    end

    it "falha com a mensagem comum, qualquer senha, sem e-mail" do
      entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)
      falhou_sem_entrar
      entrar(EMAIL_BLOQUEIO, "errada")
      falhou_sem_entrar
      expect(destinatarios).to be_empty
    end

    it "caso 2, nota das linhas 8 e 10: a 10a falha seguida bloqueia a conta e o e-mail de desbloqueio sai" do
      User.maximum_attempts.times { entrar(EMAIL_BLOQUEIO, "errada") }

      falhou_sem_entrar
      expect(@usuario.reload).to be_access_locked
      expect(desbloqueios.size).to eq(1)
      expect(destinatarios).to eq([EMAIL_BLOQUEIO])
    end

    it "controle: a mesma conta, depois de aceitar o convite, entra" do
      @usuario.update_columns(invitation_token: nil, invitation_accepted_at: Time.current)

      entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)

      entrou
    end
  end

  describe "linhas 9 e 10: conta nao confirmada" do
    before(:each) do
      @usuario.update_columns(confirmed_at: nil, confirmation_token: "pendente-confirmar",
        confirmation_sent_at: Time.current)
    end

    it "caso 2, linha 9: com a senha certa falha dizendo que precisa confirmar" do
      entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)

      falhou_sem_confirmar
      expect(destinatarios).to be_empty
    end

    it "caso 2, linha 10: com a senha errada falha com a mensagem comum" do
      entrar(EMAIL_BLOQUEIO, "errada")

      falhou_sem_entrar
      expect(destinatarios).to be_empty
    end

    it "caso 2, nota das linhas 8 e 10: a 10a falha seguida bloqueia a conta e o e-mail de desbloqueio sai" do
      User.maximum_attempts.times { entrar(EMAIL_BLOQUEIO, "errada") }

      falhou_sem_entrar
      expect(@usuario.reload).to be_access_locked
      expect(desbloqueios.size).to eq(1)
      expect(destinatarios).to eq([EMAIL_BLOQUEIO])
    end
  end

  it "caso 2, linha 11: conta bloqueada que troca a senha pelo link da recuperacao desbloqueia e a senha nova entra" do
    bloquear
    token = @usuario.send_reset_password_instructions
    ActionMailer::Base.deliveries.clear

    put "/users/password", params: { user: {
      reset_password_token: token, password: "N0va-senha!", password_confirmation: "N0va-senha!"
    } }
    expect(@usuario.reload).not_to be_access_locked
    # A troca de senha ja abre a sessao; a rota de sair e GET (sign_out_via), e
    # sem sair de verdade o "entrou" passaria com qualquer senha.
    get "/users/sign_out"

    entrar(EMAIL_BLOQUEIO, "senha-errada")
    falhou_sem_entrar
    entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)
    falhou_sem_entrar
    entrar(EMAIL_BLOQUEIO, "N0va-senha!")
    entrou
    expect(desbloqueios).to be_empty
  end

  it "caso 2: o link do e-mail de desbloqueio desbloqueia e manda entrar, sem dizer que ja esta logado" do
    10.times { entrar(EMAIL_BLOQUEIO, "errada") }
    token = ActionMailer::Base.deliveries.last.body.to_s[/unlock_token=([^"&\s]+)/, 1]
    expect(token).to be_present

    get "/users/unlock", params: { unlock_token: token }

    expect(@usuario.reload).not_to be_access_locked
    expect(flash[:notice]).to eq(I18n.t("devise.unlocks.unlocked"))
    expect(flash[:notice]).not_to include("logado")
    # O login aceita tambem o CPF: a mensagem so manda entrar de novo.
    expect(flash[:notice]).not_to match(/e-mail/i)
    entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)
    entrou
  end

  describe "caso 2, linha 12: login que fica vazio sem . e -" do
    before(:each) do
      professor = FactoryBot.create(:professor, cpf: "111.222.333-44")
      @com_cpf_em_branco = create_confirmed_user([@papel], "prof-branco@login.test", "Prof", SENHA_BLOQUEIO,
        professor: professor)
      professor.update_columns(cpf: "")
      aluno = FactoryBot.create(:student, cpf: "123.456.789-09")
      @aluno_em_branco = create_confirmed_user([@papel], "aluno-branco@login.test", "Aluno", SENHA_BLOQUEIO,
        student: aluno)
      aluno.update_columns(cpf: "")
      ActionMailer::Base.deliveries.clear
    end

    ["-", ".", "- -", " ", ".-."].each do |login|
      it "#{login.inspect} falha e a busca nao acha conta" do
        # Nem chega a procurar por CPF: em SQLite o espaco no fim distingue, em
        # MariaDB nao, e a guarda tem de valer nos dois.
        expect(User).not_to receive(:joins)
        expect(User.find_for_database_authentication(email: login)).to be_nil

        entrar(login, SENHA_BLOQUEIO)

        falhou_sem_entrar
        expect(destinatarios).to be_empty
      end
    end

    # A collation de producao (utf8mb4_unicode_ci) ignora U+200B e U+0001 e
    # trata U+00A0 e U+3000 como espaco: o login feito so deles casa com o CPF
    # em branco. Em SQLite nada disso casa: o primeiro exemplo de cada par so
    # falha em MariaDB sem a guarda; o segundo falha nos dois bancos.
    {
      "U+200B (largura zero)" => "\u200B", "U+0001 (controle)" => "\u0001",
      "U+00A0 (espaco sem quebra)" => "\u00A0", "U+3000 (espaco ideografico)" => "\u3000",
      "- U+00A0 -" => "-\u00A0-"
    }.each do |nome, login|
      it "caso 2, linha 12: #{nome} nao acha a conta de CPF em branco, pela busca nem pelo login" do
        expect(User.find_for_database_authentication(email: login)).to be_nil

        entrar(login, SENHA_BLOQUEIO)

        expect(response).not_to redirect_to("/")
        expect(@com_cpf_em_branco.reload.failed_attempts).to eq(0)
        expect(@aluno_em_branco.reload.failed_attempts).to eq(0)
        expect(destinatarios).to be_empty
      end

      it "caso 2, linha 12: #{nome} nem chega a procurar por CPF" do
        expect(User).not_to receive(:joins)

        expect(User.find_for_database_authentication(email: login)).to be_nil
      end
    end

    it "controle: o login so com letra ou digito e procurado por CPF, mesmo com ponto e hifen em volta" do
      @aluno_em_branco.student.update_columns(cpf: "123.456.789-09")

      expect(User.find_for_database_authentication(email: "123.456.789-09")).to eq(@aluno_em_branco)
      expect(User.find_for_database_authentication(email: "-12345678909-")).to eq(@aluno_em_branco)
    end

    it "controle: o CPF em branco nao impede quem usa o proprio e-mail" do
      entrar("prof-branco@login.test", SENHA_BLOQUEIO)

      entrou
    end

    it "controle: o login so de letras ainda e procurado por CPF (o criterio e letra ou digito)" do
      expect(User).to receive(:joins).twice.and_call_original

      expect(User.find_for_database_authentication(email: "abc")).to be_nil
    end

    it "controle: CPF preenchido continua achando a conta" do
      @aluno_em_branco.student.update_columns(cpf: "123.456.789-09")

      expect(User.find_for_database_authentication(email: "12345678909")).to eq(@aluno_em_branco)
    end
  end
end
