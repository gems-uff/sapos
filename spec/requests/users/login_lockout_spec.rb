# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Caso 2 do contrato: a mensagem de falha do login é sempre a mesma, a conta
# bloqueia na 10ª falha seguida e desbloqueia pelo e-mail, pela troca de senha
# da recuperação ou sozinha depois de 1 hora. Com a conta bloqueada, a senha
# certa não tem efeito nenhum.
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

  # A mensagem de conta não confirmada vem do failure app, que redireciona.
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

  it "caso 2: a mensagem exibida na falha é o texto literal do contrato" do
    entrar("ninguem@login.test", SENHA_BLOQUEIO)

    expect(flash[:alert]).to eq("E-mail, CPF ou senha inválidos.")
    expect(response.body).to include("E-mail, CPF ou senha inválidos.")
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

  describe "caso 2, linha 8: convidada, convite não aceito" do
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

  describe "caso 2, linha 15: cookie de lembrar de conta bloqueada, sem POST de login" do
    # Entra marcando "lembrar de mim" e larga a sessao, ficando so o cookie.
    before(:each) do
      post "/users/sign_in", params: { user: { email: EMAIL_BLOQUEIO, password: SENHA_BLOQUEIO, remember_me: "1" } }
      expect(cookies["remember_user_token"]).to be_present
      cookies.delete("_sapos_session")
    end

    it "nao entra e diz que a conta esta bloqueada" do
      bloquear

      get "/landing"

      expect(response).to redirect_to("/users/sign_in")
      expect(flash[:alert]).to eq(I18n.t("devise.failure.locked"))
      expect(destinatarios).to be_empty
    end

    it "controle: com a conta desbloqueada o cookie entra" do
      get "/landing"

      expect(response).to have_http_status(:ok)
    end

    it "controle, linha 4: sem o cookie, o POST de login com a senha errada e a conta bloqueada continua com a mensagem comum" do
      cookies.delete("remember_user_token")
      bloquear

      entrar(EMAIL_BLOQUEIO, "errada")

      falhou_sem_entrar
    end

    it "controle, linha 5: sem o cookie, o POST de login com a senha certa e a conta bloqueada continua com a mensagem comum" do
      cookies.delete("remember_user_token")
      bloquear

      entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)

      falhou_sem_entrar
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
    # A troca de senha já abre a sessão; a rota de sair é GET (sign_out_via), e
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
    # O login aceita também o CPF: a mensagem só manda entrar de novo.
    expect(flash[:notice]).not_to match(/e-mail/i)
    entrar(EMAIL_BLOQUEIO, SENHA_BLOQUEIO)
    entrou
  end

  # Caso 2, linha 12: o CPF em branco é o gravado sem letra nem dígito ASCII, e
  # o que o banco iguala a ele não acha a conta. As linhas marcadas "só em
  # MariaDB" dependem da collation de produção; em SQLite o mesmo cenário
  # afirma o que o SQLite faz.
  describe "caso 2, linha 12: CPF em branco" do
    senha = SENHA_BLOQUEIO
    caractere = ->(*codigos) { codigos.pack("U*") }
    largura_total = "１２３.４５６.７８９-０９"
    # [id, descrição, dono, CPF gravado, login, esperado]; esperado é :nenhuma,
    # :acha ou { sqlite: ..., mariadb: ... }
    em_branco = [
      ["12.1", "CPF vazio, login '-'", :student, "", "-", :nenhuma],
      ["12.2", "CPF '-', login '.'", :student, "-", ".", :nenhuma],
      ["12.3", "CPF '- -', login '- -'", :student, "- -", "- -", :nenhuma],
      ["12.4", "CPF '- ' (espaço no fim), login '- '", :student, "- ", "- ", :nenhuma],
      ["12.5", "CPF '-TAB', login '-TAB-'", :student, "-\t", "-\t-", :nenhuma],
      ["12.6a", "CPF '-LF', login '-LF-'", :student, "-\n", "-\n-", :nenhuma],
      ["12.6b", "CPF '-CR', login '-CR-'", :student, "-\r", "-\r-", :nenhuma],
      ["12.6c", "CPF '-U+0085', login '-U+0085-'", :student, "-\u0085", "-\u0085-", :nenhuma],
      ["12.6d", "CPF '-U+2028', login '-U+2028-'", :student, "-\u2028", "-\u2028-", :nenhuma],
      ["12.7a", "CPF '-U+200B', login U+200B", :student, "-\u200B", "\u200B", :nenhuma],
      ["12.7b", "CPF '-U+200B', login U+0001", :student, "-\u200B", "\u0001", :nenhuma],
      ["12.8a", "CPF '-U+00A0', login '-U+00A0-'", :student, "-\u00A0", "-\u00A0-", :nenhuma],
      ["12.8b", "CPF '-U+00A0', login '-U+3000-'", :student, "-\u00A0", "-\u3000-", :nenhuma],
      ["12.9a", "CPF U+064E, login U+064E", :student, "\u064E", "\u064E", :nenhuma],
      ["12.9b", "CPF U+064E, login U+0345", :student, "\u064E", "\u0345", :nenhuma],
      ["12.10a", "CPF emoji, login o mesmo emoji", :student, caractere.call(0x1F600), caractere.call(0x1F600), :nenhuma],
      ["12.10b", "CPF emoji, login outro caractere suplementar (só em MariaDB)", :student,
       caractere.call(0x1F600), caractere.call(0x1D7CF), :nenhuma],
      ["12.11a", "CPF '/', login '/'", :student, "/", "/", :nenhuma],
      ["12.11b", "CPF '*.*', login '**'", :student, "*.*", "**", :nenhuma],
      ["12.11c", "CPF '_', login '_'", :student, "_", "_", :nenhuma],
      ["12.12a", "CPF em largura total, login em ASCII (só em MariaDB)", :student,
       largura_total, "12345678909", :nenhuma],
      ["12.12b", "CPF em dígitos arábicos, login '123' (só em MariaDB)", :student, "١٢٣", "123", :nenhuma],
      ["12.12c", "CPF U+00B3, login '3' (só em MariaDB)", :student, "³", "3", :nenhuma],
      ["12.12d", "CPF U+00AA, login 'a' (só em MariaDB)", :student, "ª", "a", :nenhuma],
      ["12.12e", "CPF U+00DF, login 'ss' (só em MariaDB)", :student, "ß", "ss", :nenhuma],
      ["12.12f", "CPF U+FB01, login 'fi' (só em MariaDB)", :student, "ﬁ", "fi", :nenhuma],
      ["12.12g", "CPF U+2460, login '1' (só em MariaDB)", :student, "①", "1", :nenhuma],
      ["12.12h", "CPF U+212A (Kelvin), login o mesmo", :student, "\u212A", "\u212A", :nenhuma],
      ["12.12i", "CPF U+017F (s longo), login 's' (só em MariaDB)", :student, "ſ", "s", :nenhuma],
      ["12.13", "professor com CPF '-TAB', login '-TAB-'", :professor, "-\t", "-\t-", :nenhuma],
      ["12.14", "professor com CPF '１１１', login '111' (só em MariaDB)", :professor, "１１１", "111", :nenhuma],
    ]
    controles = [
      ["12.C1", "CPF com pontuação, login com a mesma", :student, "123.456.789-09", "123.456.789-09", :acha],
      ["12.C2", "CPF com pontuação, login sem", :student, "123.456.789-09", "12345678909", :acha],
      ["12.C3", "CPF sem pontuação, login com", :student, "12345678909", "123.456.789-09", :acha],
      ["12.C4", "CPF com pontuação, login com outra", :student, "123.456.789-09", "-1234567.8909-", :acha],
      ["12.C5", "passaporte", :student, "AB123456", "AB123456", :acha],
      ["12.C6", "professor, login sem pontuação", :professor, "111.222.333-44", "11122233344", :acha],
      ["12.C9", "CPF só com letras maiúsculas", :student, "ABCDEF", "ABCDEF", :acha],
      ["12.C10", "CPF só com letras minúsculas", :student, "abcdef", "abcdef", :acha],
      ["12.C7", "passaporte em outra caixa (a collation decide)", :student, "AB123456", "ab123456",
       { sqlite: :nenhuma, mariadb: :acha }],
      ["12.C8", "CPF com espaço no fim (a collation decide)", :student, "123.456.789-09 ", "12345678909",
       { sqlite: :nenhuma, mariadb: :acha }],
    ]

    def mariadb?
      ActiveRecord::Base.connection.adapter_name.match?(/mysql/i)
    end

    def banco
      mariadb? ? :mariadb : :sqlite
    end

    # O CPF é gravado depois da criação: a validação do aluno e do professor
    # não é o que se prova aqui.
    def dono_com_cpf(dono, cpf, rotulo)
      registro = FactoryBot.create(dono)
      usuario = create_confirmed_user([@papel], "cpf-#{rotulo}@login.test", "CPF #{rotulo}", SENHA_BLOQUEIO,
        dono => registro)
      registro.update_columns(cpf: cpf)
      ActionMailer::Base.deliveries.clear
      usuario
    end

    def logado?
      session["warden.user.user.key"].present?
    end

    (em_branco + controles).each do |id, descricao, dono, cpf, login, esperado|
      it "caso 2, linha #{id}: #{descricao}", :aggregate_failures do
        usuario = dono_com_cpf(dono, cpf, id.tr(".", "-"))
        esperado = esperado[banco] if esperado.is_a?(Hash)

        achado = User.find_for_database_authentication(email: login)
        if esperado == :acha
          expect(achado).to eq(usuario)
        else
          expect(achado).to be_nil
        end

        entrar(login, senha)
        expect(logado?).to be(esperado == :acha)
        reset! if logado?
        entrar(login, "errada")
        expect(usuario.reload.failed_attempts).to eq(esperado == :acha ? 1 : 0)
        expect(destinatarios).to be_empty
      end
    end

    # Só em MariaDB o CPF largura total iguala o ASCII; em SQLite o par não
    # existe, e o exemplo afirma o que o SQLite faz.
    it "caso 2, linha 12.S1: o CPF em branco que o banco iguala não esconde a conta de CPF de verdade" do
      fantasma = dono_com_cpf(:student, largura_total, "s1a")
      dono = dono_com_cpf(:student, "123.456.789-09", "s1b")
      expect(fantasma.id).to be < dono.id

      expect(User.find_for_database_authentication(email: "12345678909")).to eq(dono)
    end

    it "caso 2, linha 12.S2: o professor de CPF em branco que o banco iguala não esconde o aluno de CPF de verdade" do
      dono_com_cpf(:professor, largura_total, "s2a")
      aluno = dono_com_cpf(:student, "123.456.789-09", "s2b")

      expect(User.find_for_database_authentication(email: "12345678909")).to eq(aluno)
    end

    # O esquema não impede dois alunos com o mesmo usuário (user_id sem índice
    # único nem validação): o CPF conferido tem de ser o da linha que casou, não
    # o do has_one.
    [true, false].each do |branco_primeiro|
      it "caso 2, linha 12.S3#{branco_primeiro ? "a" : "b"}: usuário com dois alunos, o que casa tem CPF em branco " \
         "(#{branco_primeiro ? "criado antes" : "criado depois"})" do
        usuario = create_confirmed_user([@papel], "cpf-s3@login.test", "CPF s3", SENHA_BLOQUEIO)
        branco = mariadb? ? "１２３" : "/"
        login = mariadb? ? "123" : "/"
        cpfs = branco_primeiro ? [branco, "999"] : ["999", branco]
        cpfs.each { |cpf| FactoryBot.create(:student).update_columns(cpf: cpf, user_id: usuario.id) }

        expect(User.find_for_database_authentication(email: login)).to be_nil
      end
    end

    it "controle: o CPF em branco não impede quem usa o próprio e-mail" do
      dono_com_cpf(:professor, "", "email")

      entrar("cpf-email@login.test", SENHA_BLOQUEIO)

      entrou
    end

    it "controle: a validação do aluno aceita esses CPFs em branco (o cenário monta)" do
      cpfs = em_branco.map { |_, _, _, cpf, _, _| cpf }.uniq.reject(&:empty?)
      aceitos = cpfs.select { |cpf| Student.new(name: "x", cpf: cpf).tap(&:valid?).errors[:cpf].empty? }

      expect(aceitos).to eq(cpfs)
    end

    it "controle: o banco iguala o que os exemplos afirmam (o cenário monta)" do
      conn = ActiveRecord::Base.connection
      igual = ->(a, b) { conn.select_value("SELECT CASE WHEN #{conn.quote(a)} = #{conn.quote(b)} THEN 1 ELSE 0 END").to_i }
      pares = [["３", "3"], ["³", "3"], ["ª", "a"], ["ß", "ss"], ["ﬁ", "fi"],
               [caractere.call(0x1F600), caractere.call(0x1D7CF)], ["\t", ""], ["\u200B", ""], ["\u00A0", ""], [" ", ""]]

      resultado = pares.map { |a, b| igual.call(a, b) }

      if mariadb?
        expect(resultado).to eq([1, 1, 1, 1, 1, 1, 0, 1, 1, 1])
      else
        expect(resultado).to eq([0] * pares.size)
      end
    end
  end
end
