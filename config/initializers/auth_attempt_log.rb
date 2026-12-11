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
# O POST do sessions#create se reconhece pela chave
# env["devise.allow_params_authentication"], que o Devise grava so no create,
# antes de chamar o warden, e nao pelo opts[:recall] (o hook de ativacao do
# Devise lanca um hash sem recall na conta nao confirmada com a senha certa)
# nem pelo caminho (o endereco do login varia com query string, formato e
# subcaminho da instancia).
# O id da requisicao e o IP ja vem na linha `Started`, com a mesma tag.
module AuthAttemptLog
  LIMITE = 254

  # Warden::Manager.before_failure: so o POST de sign_in do escopo :user. A chave
  # do env vale so na requisicao do create, e a falha de pagina interna, de outro
  # escopo, do convite e da troca de senha pelo link nao a tem.
  def self.login_falhou(env, opts)
    return unless opts[:scope] == :user && env["devise.allow_params_authentication"]

    request = ActionDispatch::Request.new(env)
    valor = informado(request.params)
    # Lista ou grupo de campos: a classe basta, e o conteudo nao entra no log.
    if !valor.nil? && !valor.is_a?(String)
      return Rails.logger.info("Login falhou: login=<nao texto: #{valor.class}>")
    end

    # "login": o campo aceita e-mail, CPF ou passaporte.
    registrar("Login falhou", "login", valor) do |valor|
      # A mesma busca do login, com o valor como veio (ela nao aplica o filtro de
      # caixa e espaco do Devise); acha tambem por CPF de professor e de aluno.
      User.find_for_database_authentication(email: valor).present?
    end
  end

  # before_action dos formularios do Devise: a busca e a que o Devise faz neles,
  # com as chaves de cada fluxo (reset, confirmacao, desbloqueio). Na
  # confirmacao com reconfirmable o Devise procura antes o endereco pendente.
  def self.pedido(rotulo, params, chaves, pendente: false)
    # Estes fluxos so aceitam e-mail.
    registrar(rotulo, "email", informado(params.to_unsafe_h)) do |valor|
      (pendente && User.reconfirmable &&
        User.find_by_unconfirmed_email_with_errors(email: valor).persisted?) ||
        User.find_or_initialize_with_errors(chaves, { email: valor }, :not_found).persisted?
    end
  end

  def self.informado(params)
    atributos = params["user"]
    atributos.is_a?(Hash) ? atributos["email"] : nil
  end

  # O inspect escapa quebra de linha, controle, separadores de linha e de
  # paragrafo e nao atribuidos, mas deixa crus os invisiveis e os de direcao do
  # texto, com que o valor tentado pode esconder ou reordenar o que o
  # administrador le: formato (Cf), uso privado (Co), os espacos que nao sao o
  # ASCII (Zs), os que o Unicode marca para nao aparecer
  # (Default_Ignorable_Code_Point: preenchimentos do hangul, seletores de
  # variacao, inclusive o do emoji) e o braille vazio, que tem desenho em branco.
  # Zl, Zp e Cn ficam como garantia; os que o inspect ja escapou chegam aqui
  # como texto, sem casar.
  ESCONDIDOS = /[\p{Cf}\p{Zl}\p{Zp}\p{Co}\p{Cn}\p{Default_Ignorable_Code_Point}\u2800]|(?! )\p{Zs}/

  def self.escapar(valor)
    valor.inspect.gsub(ESCONDIDOS) do |c|
      ponto = c.ord
      ponto > 0xFFFF ? format("\\u{%X}", ponto) : format("\\u%04X", ponto)
    end
  end

  def self.registrar(rotulo, campo, valor)
    return unless valor.is_a?(String)

    existe = yield(valor)
    Rails.logger.info("#{rotulo}: #{campo}=#{escapar(valor.first(LIMITE))} conta=#{existe ? "existe" : "nao existe"}")
  end
end

Warden::Manager.before_failure do |env, opts|
  AuthAttemptLog.login_falhou(env, opts)
end
