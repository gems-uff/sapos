# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Caso 6 do contrato: o SAPOS nao usa Action Cable, entao o engine nao carrega e
# a rota /cable nao existe.
RSpec.describe "Rota do Action Cable", type: :request do
  # As exceções viram resposta, como em produção: o teste levanta por padrão.
  around(:each) do |exemplo|
    original = Rails.application.env_config["action_dispatch.show_exceptions"]
    Rails.application.env_config["action_dispatch.show_exceptions"] = :rescuable
    exemplo.run
  ensure
    Rails.application.env_config["action_dispatch.show_exceptions"] = original
  end

  it "caso 6: GET /cable recebe 404" do
    get "/cable"
    expect(response).to have_http_status(404)
  end

  it "caso 6: GET /cable com o pedido de websocket também recebe 404" do
    cabecalhos = { "Connection" => "Upgrade", "Upgrade" => "websocket",
                   "Sec-WebSocket-Version" => "13", "Sec-WebSocket-Key" => "x3JJHMbDL1EzLkh9GBhXDw==" }

    get "/cable", headers: cabecalhos
    expect(response).to have_http_status(404)
  end

  it "controle: rota que existe responde" do
    get "/users/sign_in"
    expect(response).to have_http_status(200)
  end

  it "caso 6: o engine do Action Cable não está carregado" do
    expect(defined?(ActionCable::Engine)).to be_nil
  end
end
