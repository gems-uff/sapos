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

  after(:each) do
    Rails.logger = @logger_original
  end

  def linhas
    @log.string.lines.grep(/(falhou: login|pedid[ao]: email)=/).map(&:strip)
  end

  def entrar(email, senha)
    post "/users/sign_in", params: { user: { email: email, password: senha } }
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
    end
  end

  # O hook so vale para o escopo :user, mesmo que outro escopo passasse o recall
  # do login; chamado direto, porque a aplicacao so tem esse escopo.
  it "caso 3, linha 5: a falha de outro escopo ou de outro recall nao registra" do
    env = Rack::MockRequest.env_for("/users/sign_in", method: "POST",
      params: { user: { email: "existe@log.test" } })

    AuthAttemptLog.login_falhou(env, scope: :admin, recall: AuthAttemptLog::RECALL_DO_LOGIN)
    AuthAttemptLog.login_falhou(env, scope: :user, recall: "outro/controller#new")
    AuthAttemptLog.login_falhou(env, scope: :user)
    expect(linhas).to be_empty

    AuthAttemptLog.login_falhou(env, scope: :user, recall: AuthAttemptLog::RECALL_DO_LOGIN)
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
end
