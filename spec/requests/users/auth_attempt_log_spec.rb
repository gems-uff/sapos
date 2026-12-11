# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O :email esta no filter_parameters, entao a linha de parametros nao diz qual
# e-mail foi tentado num login que falha. A linha propria vem do
# Warden::Manager.before_failure (config/initializers/auth_attempt_log.rb).
RSpec.describe "Registro do valor tentado no login que falha e nos formularios do Devise", type: :request do
  SENHA_LOG = "A1b2c3d4!"

  before(:each) do
    @papel = FactoryBot.create(:role_desconhecido)
    @usuario = create_confirmed_user([@papel], "Existe@log.test", "Existe", SENHA_LOG)
    @log = StringIO.new
    @logger_original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(@log)
    # O contrato fixa o nivel info: uma linha em debug nao sai em producao.
    Rails.logger.level = Logger::INFO
  end

  # So repoe o que o before chegou a guardar: se ele falhou antes, repor
  # deixaria o Rails.logger nil para os grupos seguintes.
  after(:each) do
    Rails.logger = @logger_original if @logger_original
  end

  def linhas
    @log.string.lines.grep(/(falhou: login|pedid[ao]: email)=/).map(&:strip)
  end

  def entrar(email, senha)
    post "/users/sign_in", params: { user: { email: email, password: senha } }
  end

  def nao_confirmada
    usuario = User.create!(roles: [@papel], email: "nconf@log.test", name: "Nconf", password: SENHA_LOG)
    expect(usuario).not_to be_confirmed
    usuario
  end

  def bloqueada
    @usuario.lock_access!(send_instructions: false)
    @usuario
  end

  def convidada
    usuario = User.invite!({ email: "conv@log.test", name: "Conv", roles: [@papel] }, @usuario)
    expect(usuario).to be_invited_to_sign_up
    usuario
  end

  # Entra marcando "lembrar de mim" e larga a sessao, ficando so o cookie.
  def lembrar(email)
    post "/users/sign_in", params: { user: { email: email, password: SENHA_LOG, remember_me: "1" } }
    expect(cookies["remember_user_token"]).to be_present
    cookies.delete("_sapos_session")
    limpar_log
  end

  def abrir_sessao(email)
    post "/users/sign_in", params: { user: { email: email, password: SENHA_LOG } }
    expect(response).to have_http_status(:redirect)
    limpar_log
  end

  def limpar_log
    @log.truncate(0)
    @log.rewind
  end

  # O controle dos exemplos de ausencia: o vizinho que faz o POST de login que
  # falha, sem o estado do exemplo (outra sessao, sem cookie), e gera a linha.
  def controle_gera_a_linha
    limpar_log
    open_session do |outra|
      outra.post "/users/sign_in", params: { user: { email: "ninguem@log.test", password: "errada" } }
    end
    expect(linhas).to eq(['Login falhou: login="ninguem@log.test" conta=nao existe'])
  end

  def com_csrf_ligado
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  it "caso 3, linha 1: registra o e-mail e que a conta existe" do
    entrar("existe@log.test", "errada")

    expect(linhas).to eq(['Login falhou: login="existe@log.test" conta=existe'])
  end

  it "caso 3, linha 2: registra o e-mail e que a conta nao existe" do
    entrar("ninguem@log.test", "errada")

    expect(linhas).to eq(['Login falhou: login="ninguem@log.test" conta=nao existe'])
  end

  # A busca do log e a do login, com o valor como veio: onde o banco acha a
  # conta com a caixa diferente (MariaDB, collation case-insensitive) o log diz
  # "existe"; no SQLite, que compara por byte, diz "nao existe", como o login.
  it "caso 3, linha 1: a conta com caixa diferente consta como o banco a acha, igual ao login" do
    acha = User.find_for_database_authentication(email: "EXISTE@LOG.TEST").present?

    entrar("EXISTE@LOG.TEST", "errada")

    expect(linhas).to eq(['Login falhou: login="EXISTE@LOG.TEST" conta=' + (acha ? "existe" : "nao existe")])
  end

  it "caso 3, linha 1: o valor com espaco nas pontas nao e aparado antes da busca (como o login)" do
    acha = User.find_for_database_authentication(email: " existe@log.test ").present?

    entrar(" existe@log.test ", "errada")

    expect(acha).to be(false)
    expect(linhas).to eq(['Login falhou: login=" existe@log.test " conta=nao existe'])
  end

  it "caso 3, linha 2: o valor de 300 caracteres sai cortado em 254" do
    entrar("a" * 300, "errada")

    expect(linhas).to eq([%(Login falhou: login="#{"a" * 254}" conta=nao existe)])
  end

  it "caso 3, linha 2: o valor de 254 caracteres sai inteiro" do
    entrar("a" * 254, "errada")

    expect(linhas).to eq([%(Login falhou: login="#{"a" * 254}" conta=nao existe)])
  end

  it "caso 3, linha 2: aspas, barra e quebra de linha saem escapadas, numa linha so" do
    entrar(%(a"b\\c\nd), "errada")

    expect(linhas).to eq([%(Login falhou: login="a\\"b\\\\c\\nd" conta=nao existe)])
    expect(@log.string.lines.grep(/Login falhou/).size).to eq(1)
  end

  # Qualquer forma do endereco do login: query string, formato e subcaminho.
  {
    "query string" => ["/users/sign_in?utm=1", {}],
    "formato .html" => ["/users/sign_in.html", {}],
    "formato .json" => ["/users/sign_in.json", {}],
    "instancia sob subcaminho" => ["/users/sign_in", { "SCRIPT_NAME" => "/sapos" }],
  }.each do |forma, (caminho, env)|
    describe "login em #{forma}" do
      def entrar_em(caminho, env, valor)
        post caminho, params: { user: { email: valor, password: "errada" } }, env: env
      end

      it "caso 3, linha 1: registra a conta que existe" do
        entrar_em(caminho, env, "existe@log.test")

        expect(linhas).to eq(['Login falhou: login="existe@log.test" conta=existe'])
      end

      it "caso 3, linha 2: registra a conta que nao existe" do
        entrar_em(caminho, env, "ninguem@log.test")

        expect(linhas).to eq(['Login falhou: login="ninguem@log.test" conta=nao existe'])
      end

      it "caso 3, linha 3: registra so a classe do que nao e texto" do
        entrar_em(caminho, env, ["SenhaSecreta123"])

        expect(@log.string.lines.grep(/Login falhou/).map(&:strip)).to eq(["Login falhou: login=<nao texto: Array>"])
        expect(@log.string).not_to include("SenhaSecreta123")
      end

      it "caso 3, linha 4: nao registra o login que da certo" do
        post caminho, params: { user: { email: "existe@log.test", password: SENHA_LOG } }, env: env

        expect(linhas).to be_empty
      end

      it "caso 3, linha 1: registra a conta nao confirmada com a senha certa" do
        nao_confirmada
        post caminho, params: { user: { email: "nconf@log.test", password: SENHA_LOG } }, env: env

        if caminho.end_with?(".json")
          expect(response).to have_http_status(:unauthorized)
        else
          expect(flash[:alert]).to eq(I18n.t("devise.failure.unconfirmed"))
        end
        expect(linhas).to eq(['Login falhou: login="nconf@log.test" conta=existe'])
      end
    end
  end

  it "caso 3, linha 1: registra a conta nao confirmada com a senha certa, com o JSON no corpo" do
    nao_confirmada
    post "/users/sign_in.json", params: { user: { email: "nconf@log.test", password: SENHA_LOG } }.to_json,
      headers: { "CONTENT_TYPE" => "application/json", "ACCEPT" => "application/json" }

    expect(response).to have_http_status(:unauthorized)
    expect(linhas).to eq(['Login falhou: login="nconf@log.test" conta=existe'])
  end

  # O hook so vale para o POST do login (o Devise grava a chave no env antes de
  # chamar o warden) do escopo :user; chamado direto, porque a aplicacao so tem
  # esse escopo.
  it "caso 3, linha 5: a falha de outro escopo ou sem a chave do login nao registra" do
    env = Rack::MockRequest.env_for("/users/sign_in", method: "POST",
      params: { user: { email: "existe@log.test" } })
    env_login = env.merge("devise.allow_params_authentication" => true)

    AuthAttemptLog.login_falhou(env_login, scope: :admin)
    AuthAttemptLog.login_falhou(env, scope: :user)
    expect(linhas).to be_empty

    AuthAttemptLog.login_falhou(env_login, scope: :user)
    expect(linhas).to eq(['Login falhou: login="existe@log.test" conta=existe'])
  end

  it "caso 3, linha 2: registra como foi digitado um valor sem @" do
    entrar("SenhaSecreta123", "errada")

    expect(linhas).to eq(['Login falhou: login="SenhaSecreta123" conta=nao existe'])
  end

  it "caso 3, linha 2: registra como foi digitado um valor com espaco" do
    entrar("minha senha", "errada")

    expect(linhas).to eq(['Login falhou: login="minha senha" conta=nao existe'])
  end

  it "caso 3, linha 1: registra o CPF digitado com pontos e traco e que a conta de aluno existe" do
    aluno = FactoryBot.create(:student, cpf: "123.456.789-09")
    create_confirmed_user([@papel], "aluno@log.test", "Aluno", SENHA_LOG, student: aluno)

    entrar("123.456.789-09", "errada")

    expect(linhas).to eq(['Login falhou: login="123.456.789-09" conta=existe'])
  end

  it "caso 3, linha 1: registra o CPF de professor, sem pontuacao, e que a conta existe" do
    professor = FactoryBot.create(:professor, cpf: "111.222.333-44")
    create_confirmed_user([@papel], "prof@log.test", "Prof", SENHA_LOG, professor: professor)

    entrar("11122233344", "errada")

    expect(linhas).to eq(['Login falhou: login="11122233344" conta=existe'])
  end

  it "caso 3, linha 2: registra o CPF que nao pertence a conta nenhuma" do
    entrar("987.654.321-00", "errada")

    expect(linhas).to eq(['Login falhou: login="987.654.321-00" conta=nao existe'])
  end

  {
    "lista" => [["SenhaSecreta123"], "Array"],
    "grupo de campos" => [{ "a" => "SenhaSecreta123" }, "ActiveSupport::HashWithIndifferentAccess"],
  }.each do |nome, (valor, classe)|
    it "caso 3, linha 3: #{nome} no lugar do texto registra so a classe, sem conteudo nem conta=" do
      post "/users/sign_in", params: { user: { email: valor, password: "errada" } }

      expect(response).not_to have_http_status(:internal_server_error)
      expect(flash[:alert]).to eq(I18n.t("devise.failure.invalid"))
      expect(@log.string.lines.grep(/Login falhou/).map(&:strip)).to eq(["Login falhou: login=<nao texto: #{classe}>"])
      expect(@log.string).not_to include("SenhaSecreta123")
    end
  end

  it "caso 3, linha 5: user que nao e grupo de campos nao quebra e nao registra" do
    post "/users/sign_in", params: { user: "SenhaSecreta@123" }

    expect(linhas).to be_empty
  end

  it "caso 3, linha 4: nao gera a linha no login bem-sucedido" do
    entrar("existe@log.test", SENHA_LOG)

    expect(response).to have_http_status(:redirect)
    expect(linhas).to be_empty
  end

  it "caso 3, linha 5: nao gera a linha no acesso sem login a pagina interna" do
    get "/students"

    expect(response).to redirect_to("/users/sign_in")
    expect(linhas).to be_empty
  end

  it "caso 3, linha 5: nao gera a linha na falha de outro escopo ou rota" do
    post "/users/profile", params: { user: { email: "existe@log.test" } }

    expect(linhas).to be_empty
  end

  {
    "recuperacao de senha" => ["/users/password", "Recuperacao de senha pedida"],
    "reenvio de confirmacao" => ["/users/confirmation", "Confirmacao pedida"],
    "reenvio de desbloqueio" => ["/users/unlock", "Desbloqueio pedido"],
  }.each do |fluxo, (caminho, rotulo)|
    describe fluxo do
      def pedir(caminho, email)
        post caminho, params: { user: { email: email } }
      end

      it "caso 3, linha 6: registra o valor e que a conta existe" do
        pedir(caminho, "existe@log.test")

        expect(linhas).to eq([%(#{rotulo}: email="existe@log.test" conta=existe)])
      end

      it "caso 3, linha 7: registra o valor e que a conta nao existe" do
        pedir(caminho, "ninguem@log.test")

        expect(linhas).to eq([%(#{rotulo}: email="ninguem@log.test" conta=nao existe)])
      end

      it "caso 3, linha 6: acha a conta sem diferenciar caixa nem espacos nas pontas" do
        pedir(caminho, " EXISTE@LOG.TEST ")

        expect(linhas).to eq([%(#{rotulo}: email=" EXISTE@LOG.TEST " conta=existe)])
      end

      it "caso 3, linha 7: registra como foi digitado um valor sem @" do
        pedir(caminho, "SenhaSecreta123")

        expect(linhas).to eq([%(#{rotulo}: email="SenhaSecreta123" conta=nao existe)])
      end

      it "caso 3, linha 8: nao registra no GET do formulario" do
        get "#{caminho}/new"

        expect(linhas).to be_empty
      end

      it "caso 3, linha 8: nao registra no GET do formulario, nem com o e-mail na URL" do
        get "#{caminho}/new", params: { user: { email: "existe@log.test" } }

        expect(linhas).to be_empty
      end
    end
  end

  describe "reenvio de confirmacao com troca de e-mail pendente" do
    it "caso 3, linha 6: o endereco novo da troca pendente conta como conta que existe" do
      @usuario.update!(email: "novo-endereco@log.test")
      expect(@usuario.reload.unconfirmed_email).to eq("novo-endereco@log.test")

      post "/users/confirmation", params: { user: { email: "novo-endereco@log.test" } }

      expect(linhas).to eq(['Confirmacao pedida: email="novo-endereco@log.test" conta=existe'])
    end

    it "caso 3, linha 6: o endereco antigo, ainda o da conta, tambem existe" do
      @usuario.update!(email: "novo-endereco@log.test")

      post "/users/confirmation", params: { user: { email: "existe@log.test" } }

      expect(linhas).to eq(['Confirmacao pedida: email="existe@log.test" conta=existe'])
    end

    it "caso 3, linha 7: endereco que nao e de ninguem nao existe" do
      @usuario.update!(email: "novo-endereco@log.test")

      post "/users/confirmation", params: { user: { email: "outro-endereco@log.test" } }

      expect(linhas).to eq(['Confirmacao pedida: email="outro-endereco@log.test" conta=nao existe'])
    end

    it "caso 3, linha 6: nos outros dois formularios o endereco pendente nao conta" do
      @usuario.update!(email: "novo-endereco@log.test")

      post "/users/password", params: { user: { email: "novo-endereco@log.test" } }

      expect(linhas).to eq(['Recuperacao de senha pedida: email="novo-endereco@log.test" conta=nao existe'])
    end
  end

  describe "login que falha pelo estado da conta" do
    it "caso 3, linha 1: senha errada em conta bloqueada" do
      bloqueada
      entrar("existe@log.test", "errada")

      expect(flash[:alert]).to eq(I18n.t("devise.failure.invalid"))
      expect(linhas).to eq(['Login falhou: login="existe@log.test" conta=existe'])
    end

    it "caso 3, linha 1: senha certa em conta bloqueada" do
      bloqueada
      entrar("existe@log.test", SENHA_LOG)

      expect(flash[:alert]).to eq(I18n.t("devise.failure.invalid"))
      expect(linhas).to eq(['Login falhou: login="existe@log.test" conta=existe'])
    end

    it "caso 3, linha 1: convite pendente" do
      convidada
      entrar("conv@log.test", "errada")

      expect(linhas).to eq(['Login falhou: login="conv@log.test" conta=existe'])
    end

    it "caso 3, linha 1: senha errada em conta nao confirmada" do
      nao_confirmada
      entrar("nconf@log.test", "errada")

      expect(linhas).to eq(['Login falhou: login="nconf@log.test" conta=existe'])
    end

    it "caso 3, linha 1: a 10a falha, que bloqueia a conta" do
      @usuario.update_columns(failed_attempts: 9)
      entrar("existe@log.test", "errada")

      expect(@usuario.reload).to be_access_locked
      expect(linhas).to eq(['Login falhou: login="existe@log.test" conta=existe'])
    end

    it "caso 3, linha 1: senha vazia" do
      entrar("existe@log.test", "")

      expect(linhas).to eq(['Login falhou: login="existe@log.test" conta=existe'])
    end

    it "caso 3, linha 4a: campo vazio registra login vazio, conta nao existe" do
      entrar("", "errada")

      expect(linhas).to eq(['Login falhou: login="" conta=nao existe'])
    end

    it "caso 3, linha 3: arquivo no campo registra so a classe" do
      arquivo = Rack::Test::UploadedFile.new(StringIO.new("SenhaSecreta123"), "text/plain", original_filename: "a.txt")
      post "/users/sign_in", params: { user: { email: arquivo, password: "errada" } }

      expect(@log.string.lines.grep(/Login falhou/).map(&:strip))
        .to eq(["Login falhou: login=<nao texto: ActionDispatch::Http::UploadedFile>"])
      expect(@log.string).not_to include("SenhaSecreta123")
    end

    it "caso 3, linha 3: numero no JSON registra so a classe" do
      post "/users/sign_in.json", params: { user: { email: 123, password: "errada" } }.to_json,
        headers: { "CONTENT_TYPE" => "application/json", "ACCEPT" => "application/json" }

      expect(@log.string.lines.grep(/Login falhou/).map(&:strip)).to eq(["Login falhou: login=<nao texto: Integer>"])
    end
  end

  describe "login com a sessao ou o cookie de outra conta no navegador" do
    it "caso 3, linha 4: POST de login com sessao aberta nao registra" do
      abrir_sessao("existe@log.test")
      create_confirmed_user([@papel], "outra@log.test", "Outra", SENHA_LOG)

      entrar("outra@log.test", "errada")

      expect(response).to redirect_to("/")
      expect(linhas).to be_empty
      controle_gera_a_linha
    end

    it "caso 3, linha 5: sessao de conta bloqueada depois, em pagina interna, nao registra" do
      abrir_sessao("existe@log.test")
      bloqueada

      get "/students"

      expect(flash[:alert]).to eq(I18n.t("devise.failure.locked"))
      expect(linhas).to be_empty
      controle_gera_a_linha
    end

    it "caso 3, linha 5: cookie de lembrar de conta bloqueada, em pagina interna, nao registra" do
      lembrar("existe@log.test")
      bloqueada

      get "/students"

      expect(response).to redirect_to("/users/sign_in")
      expect(linhas).to be_empty
      controle_gera_a_linha
    end

    it "caso 3, linha 5a: cookie de lembrar de conta bloqueada, com credencial de outra conta, registra" do
      create_confirmed_user([@papel], "outra@log.test", "Outra", SENHA_LOG)
      lembrar("existe@log.test")
      bloqueada

      entrar("outra@log.test", SENHA_LOG)

      expect(flash[:alert]).to eq(I18n.t("devise.failure.invalid"))
      expect(linhas).to eq(['Login falhou: login="outra@log.test" conta=existe'])
    end

    it "caso 3, linha 5a: cookie de lembrar de conta que deixou de estar confirmada, com credencial de outra conta, registra" do
      create_confirmed_user([@papel], "outra@log.test", "Outra", SENHA_LOG)
      lembrar("existe@log.test")
      @usuario.update_columns(confirmed_at: nil)

      entrar("outra@log.test", "errada")

      expect(flash[:alert]).to eq(I18n.t("devise.failure.unconfirmed"))
      expect(linhas).to eq(['Login falhou: login="outra@log.test" conta=existe'])
    end

    it "caso 3, linha 5a: sessao de conta bloqueada depois, seguida de POST de login com outra credencial, registra" do
      abrir_sessao("existe@log.test")
      bloqueada

      entrar("ninguem@log.test", "errada")

      expect(flash[:alert]).to eq(I18n.t("devise.failure.locked"))
      expect(linhas).to eq(['Login falhou: login="ninguem@log.test" conta=nao existe'])
    end
  end

  describe "falha sem credencial do login" do
    it "caso 3, linha 5: POST interno sem login com user[email] nao registra" do
      post "/students", params: { user: { email: "existe@log.test", password: "errada" } }

      expect(response).to redirect_to("/users/sign_in")
      expect(linhas).to be_empty
      controle_gera_a_linha
    end

    it "caso 3, linha 5: POST de convite sem login com user[email] nao registra" do
      post "/users/invitation", params: { user: { email: "existe@log.test" } }

      expect(response).to redirect_to("/users/sign_in")
      expect(linhas).to be_empty
      controle_gera_a_linha
    end

    it "caso 3, linha 5: troca de senha pelo link em conta nao confirmada, com user[email] forjado, nao registra" do
      usuario = nao_confirmada
      token = usuario.send(:set_reset_password_token)

      put "/users/password", params: { user: { reset_password_token: token, password: "Nova1234!x",
        password_confirmation: "Nova1234!x", email: "existe@log.test" } }

      expect(flash[:alert]).to eq(I18n.t("devise.failure.unconfirmed"))
      expect(linhas).to be_empty
      controle_gera_a_linha
    end

    it "caso 3, linha 5: POST de login sem user e sem a chave email nao registra" do
      post "/users/sign_in"
      expect(linhas).to be_empty

      post "/users/sign_in", params: { user: { password: "errada" } }
      expect(linhas).to be_empty
      controle_gera_a_linha
    end

    it "caso 3, linha 5: POST de login com token CSRF invalido nao registra" do
      com_csrf_ligado do
        entrar("existe@log.test", "errada")
      end

      expect(response).to redirect_to("/users/sign_in")
      expect(linhas).to be_empty
      controle_gera_a_linha
    end
  end

  # O inspect escapa quebra de linha, controle, separadores de linha e nao
  # atribuidos, mas deixa crus os invisiveis e os de direcao do texto, que mudam
  # o que o administrador le no log.
  describe "valor com caractere que nao se ve" do
    {
      "U+200B (formato)" => ["\u200B", "\\u200B"],
      "U+202E (direcao do texto)" => ["\u202E", "\\u202E"],
      "U+00A0 (espaco que nao e o ASCII)" => ["\u00A0", "\\u00A0"],
      "U+E000 (uso privado)" => ["\uE000", "\\uE000"],
      "U+F0000 (uso privado, fora do plano basico)" => ["\u{F0000}", "\\u{F0000}"],
      "U+3164 (preenchimento do hangul)" => ["\u3164", "\\u3164"],
      "U+FFA0 (preenchimento do hangul, meia largura)" => ["\uFFA0", "\\uFFA0"],
      "U+115F (preenchimento inicial do hangul)" => ["\u115F", "\\u115F"],
      "U+1160 (preenchimento medial do hangul)" => ["\u1160", "\\u1160"],
      "U+034F (combinador que nao se ve)" => ["\u034F", "\\u034F"],
      "U+17B4 (vogal khmer que nao se ve)" => ["\u17B4", "\\u17B4"],
      "U+FE0F (seletor de variacao)" => ["\uFE0F", "\\uFE0F"],
      "U+E0100 (seletor de variacao, fora do plano basico)" => ["\u{E0100}", "\\u{E0100}"],
      "U+2800 (braille vazio)" => ["\u2800", "\\u2800"],
      # Controles: o inspect ja escapa estes, e eles seguem escapados.
      "U+2028 (separador de linha, controle)" => ["\u2028", "\\u2028"],
      "U+0378 (nao atribuido, controle)" => ["\u0378", "\\u0378"],
    }.each do |nome, (cru, escapado)|
      it "caso 3, linha 2: escapa #{nome} no login" do
        entrar("a#{cru}b@log.test", "errada")

        expect(linhas).to eq([%(Login falhou: login="a#{escapado}b@log.test" conta=nao existe)])
      end
    end

    it "caso 3, linha 2: deixa acento, cedilha e emoji como vieram e escapa o LF" do
      entrar("a\u00E7\u{1F600}\nb@log.test", "errada")

      expect(linhas).to eq([%(Login falhou: login="a\u00E7\u{1F600}\\nb@log.test" conta=nao existe)])
    end

    # O seletor de variacao do emoji tambem e um caractere que nao se ve: o
    # coracao vermelho sai como o coracao seguido do seletor escapado.
    it "caso 3, linha 2: escapa o seletor de variacao do emoji" do
      entrar("a\u2764\uFE0Fb@log.test", "errada")

      expect(linhas).to eq([%(Login falhou: login="a\u2764\\uFE0Fb@log.test" conta=nao existe)])
    end

    {
      "recuperacao de senha" => ["/users/password", "Recuperacao de senha pedida"],
      "reenvio de confirmacao" => ["/users/confirmation", "Confirmacao pedida"],
      "reenvio de desbloqueio" => ["/users/unlock", "Desbloqueio pedido"],
    }.each do |fluxo, (caminho, rotulo)|
      it "caso 3, linha 7: escapa U+200B e U+202E em #{fluxo}" do
        post caminho, params: { user: { email: "a\u200Bb\u202E@log.test" } }

        expect(linhas).to eq([%(#{rotulo}: email="a\\u200Bb\\u202E@log.test" conta=nao existe)])
      end

      it "caso 3, linha 7: deixa acento e emoji como vieram em #{fluxo}" do
        post caminho, params: { user: { email: "\u00E7\u{1F600}@log.test" } }

        expect(linhas).to eq([%(#{rotulo}: email="\u00E7\u{1F600}@log.test" conta=nao existe)])
      end
    end
  end
end
