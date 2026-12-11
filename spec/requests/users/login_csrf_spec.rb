# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# POST de login recusado por token CSRF inválido não testa a credencial: o
# ApplicationController#notify_invalid_token lê o usuário da sessão sem rodar
# estratégia (a de senha leria os parâmetros do POST recusado).
RSpec.describe "Login com token CSRF invalido", type: :request do
  SENHA_CSRF = "A1b2c3d4!"

  before(:each) do
    @papel = FactoryBot.create(:role_desconhecido)
    @usuario = create_confirmed_user([@papel], "existe@csrf.test", "Existe", SENHA_CSRF)
    @log = StringIO.new
    @logger_original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(@log)
    Rails.logger.level = Logger::INFO
  end

  # So repoe o que o before chegou a guardar: se ele falhou antes, repor
  # deixaria o Rails.logger nil para os grupos seguintes.
  after(:each) do
    Rails.logger = @logger_original if @logger_original
  end

  def com_csrf_ligado
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  def linhas
    @log.string.lines.grep(/falhou: login=/).map(&:strip)
  end

  def nao_confirmada
    usuario = User.create!(roles: [@papel], email: "nconf@csrf.test", name: "Nconf", password: SENHA_CSRF)
    expect(usuario).not_to be_confirmed
    usuario
  end

  # O GET do formulário basta para a sessão ganhar conteúdo (o _csrf_token).
  def abrir_formulario
    get "/users/sign_in"
    expect(session.to_hash.except("session_id")).to be_present
  end

  def post_forjado(email, senha)
    post "/users/sign_in", params: { authenticity_token: "forjado", user: { email: email, password: senha } }
  end

  def logado?
    session["warden.user.user.key"].present?
  end

  # Entra marcando "lembrar de mim" e larga a sessão, ficando só o cookie.
  def lembrar(email)
    post "/users/sign_in", params: { user: { email: email, password: SENHA_CSRF, remember_me: "1" } }
    expect(cookies["remember_user_token"]).to be_present
    cookies.delete("_sapos_session")
    @log.truncate(0)
    @log.rewind
  end

  [true, false].each do |com_sessao|
    contexto = com_sessao ? "com sessao no navegador" : "sem sessao no navegador"

    it "caso 2, linha 13: #{contexto}, senha certa falha sem entrar" do
      com_csrf_ligado do
        abrir_formulario if com_sessao
        post_forjado("existe@csrf.test", SENHA_CSRF)
      end

      expect(response).to be_redirect
      expect(flash[:alert]).to eq(I18n.t(com_sessao ? "errors.invalid_form_token" : "errors.session_expired"))
      expect(logado?).to be(false)
      get "/users/sign_in"
      expect(response).not_to redirect_to("/") # quem está logado iria para a raiz
    end

    it "caso 2, linha 14: #{contexto}, senha errada nao conta falha para a conta" do
      com_csrf_ligado do
        abrir_formulario if com_sessao
        post_forjado("existe@csrf.test", "errada")
      end

      expect(flash[:alert]).to eq(I18n.t(com_sessao ? "errors.invalid_form_token" : "errors.session_expired"))
      expect(@usuario.reload.failed_attempts).to eq(0)
    end
  end

  it "caso 3, linha 5: com sessao no navegador, conta nao confirmada e senha certa nao geram linha" do
    nao_confirmada
    com_csrf_ligado do
      abrir_formulario
      post_forjado("nconf@csrf.test", SENHA_CSRF)
    end

    expect(response).to be_redirect
    expect(linhas).to be_empty
  end

  # A falha da sessão de conta bloqueada vem do hook de ativação, antes da
  # conferência do token, e a linha diz o valor digitado.
  it "caso 3, linha 5a: sessao de conta bloqueada gera a linha com o valor digitado" do
    post "/users/sign_in", params: { user: { email: "existe@csrf.test", password: SENHA_CSRF } }
    expect(logado?).to be(true)
    @usuario.lock_access!(send_instructions: false)
    @log.truncate(0)
    @log.rewind

    com_csrf_ligado { post_forjado("outra@csrf.test", "errada") }

    expect(flash[:alert]).to eq(I18n.t("devise.failure.locked"))
    expect(linhas).to eq(['Login falhou: login="outra@csrf.test" conta=nao existe'])
  end

  # O cookie de conta bloqueada é só recusado, sem interromper: o token
  # recusado corta o login antes da credencial digitada.
  it "caso 3, linha 5a: cookie de conta bloqueada, com token inválido, não gera linha" do
    lembrar("existe@csrf.test")
    @usuario.lock_access!(send_instructions: false)

    com_csrf_ligado { post_forjado("outra@csrf.test", "errada") }

    expect(linhas).to be_empty
  end

  # O cookie de conta não confirmada é aceito e o hook de ativação a recusa,
  # antes da conferência do token, como na sessão.
  it "caso 3, linha 5a: cookie de conta não confirmada, com token inválido, gera a linha com o valor digitado" do
    lembrar("existe@csrf.test")
    @usuario.update_columns(confirmed_at: nil)

    com_csrf_ligado { post_forjado("outra@csrf.test", "errada") }

    expect(flash[:alert]).to eq(I18n.t("devise.failure.unconfirmed"))
    expect(linhas).to eq(['Login falhou: login="outra@csrf.test" conta=nao existe'])
  end

  it "controle: com token valido, a conta nao confirmada com senha certa gera a linha (caso 3, linha 1)" do
    nao_confirmada
    com_csrf_ligado do
      get "/users/sign_in"
      token = response.body[/name="authenticity_token" value="([^"]+)"/, 1]
      expect(token).to be_present
      post "/users/sign_in", params: { authenticity_token: token, user: { email: "nconf@csrf.test", password: SENHA_CSRF } }
    end

    expect(flash[:alert]).to eq(I18n.t("devise.failure.unconfirmed"))
    expect(linhas).to eq(['Login falhou: login="nconf@csrf.test" conta=existe'])
  end

  it "controle: o e-mail de erro leva o usuario que ja estava na sessao" do
    post "/users/sign_in", params: { user: { email: "existe@csrf.test", password: SENHA_CSRF } }
    expect(logado?).to be(true)

    dados = nil
    allow(ExceptionNotifier).to receive(:notify_exception) { |_e, opts| dados = opts[:data] }
    # O logout de verdade é GET (sign_out_via) e o Rails não confere o token em
    # GET; o POST interno é a requisição recusada que leva a sessão do usuário.
    com_csrf_ligado { post "/students", params: { authenticity_token: "forjado" } }

    expect(dados).to include(user_id: @usuario.id)
    expect(logado?).to be(true)
  end

  # Os callbacks do Warden lançam :warden para conta bloqueada, e o lançamento
  # dentro do tratamento da exceção trocaria o aviso do token pelo da conta e
  # engoliria o e-mail de erro.
  it "controle: sessao de conta bloqueada, POST interno com token invalido, notifica e avisa do token" do
    post "/users/sign_in", params: { user: { email: "existe@csrf.test", password: SENHA_CSRF } }
    expect(logado?).to be(true)
    @usuario.lock_access!(send_instructions: false)

    dados = nil
    allow(ExceptionNotifier).to receive(:notify_exception) { |_e, opts| dados = opts[:data] }
    com_csrf_ligado { post "/students", params: { authenticity_token: "forjado" } }

    expect(flash[:alert]).to eq(I18n.t("errors.invalid_form_token"))
    expect(dados).to include(user_id: @usuario.id)
  end
end
