# frozen_string_literal: true

# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# Reason: o :email esta no filter_parameters (filter_parameter_logging.rb), entao
# a linha de parametros do Rails nao diz qual valor foi tentado, e quem
# investiga acesso indevido fica sem ponto de partida. Estas linhas registram o
# valor cru do campo na autenticacao que falha e em todo envio dos formularios
# de recuperacao de senha, reenvio de confirmacao e reenvio de desbloqueio,
# para mapear tentativas de acesso. Nesses tres a resposta nao diz mais se a
# conta existe (config.paranoid), e o log passa a ser o unico lugar que diz.
# O login aceita e-mail ou CPF (ou passaporte), por isso nao ha como reconhecer
# "so e-mail"; os outros tres so aceitam e-mail. O log e so do administrador da
# maquina; a decisao sera reavaliada.
# O Devise reescreve o PATH_INFO antes do hook; a rota original vem em
# opts[:attempted_path].
# O id da requisicao e o IP ja vem na linha `Started`, com a mesma tag.
module AuthAttemptLog
  LIMITE = 254

  # Warden::Manager.before_failure: so o POST de sign_in do escopo :user.
  def self.login_falhou(env, opts)
    return unless opts[:scope] == :user

    request = ActionDispatch::Request.new(env)
    return unless request.post? && opts[:attempted_path] == Rails.application.routes.url_helpers.user_session_path

    valor = informado(request.params)
    # Lista ou grupo de campos: a classe basta, e o conteudo nao entra no log.
    if !valor.nil? && !valor.is_a?(String)
      return Rails.logger.info("Login falhou: login=<nao texto: #{valor.class}>")
    end

    # "login": o campo aceita e-mail, CPF ou passaporte.
    registrar("Login falhou", "login", valor) do |valor|
      # Mesmo caminho do login, que tambem acha por CPF de professor e de aluno.
      User.find_for_database_authentication(filtrar(valor)).present?
    end
  end

  # before_action dos formularios do Devise: a busca e a que o Devise faz neles,
  # com as chaves de cada fluxo (reset, confirmacao, desbloqueio).
  def self.pedido(rotulo, params, chaves)
    # Estes fluxos so aceitam e-mail.
    registrar(rotulo, "email", informado(params.to_unsafe_h)) do |valor|
      User.find_or_initialize_with_errors(chaves, { email: valor }, :not_found).persisted?
    end
  end

  def self.informado(params)
    atributos = params["user"]
    atributos.is_a?(Hash) ? atributos["email"] : nil
  end

  def self.registrar(rotulo, campo, valor)
    return unless valor.is_a?(String)

    existe = yield(valor)
    Rails.logger.info("#{rotulo}: #{campo}=#{valor.first(LIMITE).inspect} conta=#{existe ? "existe" : "nao existe"}")
  end

  # O filtro do Devise (caixa e espacos) e protegido; a mesma chamada que o login faz.
  def self.filtrar(valor)
    User.send(:devise_parameter_filter).filter(email: valor)
  end
end

Warden::Manager.before_failure do |env, opts|
  AuthAttemptLog.login_falhou(env, opts)
end
