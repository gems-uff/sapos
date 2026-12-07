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

  it "caso 3, linha 1: acha a conta sem diferenciar caixa" do
    entrar("EXISTE@LOG.TEST", "errada")

    expect(linhas).to eq(['Login falhou: login="EXISTE@LOG.TEST" conta=existe'])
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
    end
  end
end
