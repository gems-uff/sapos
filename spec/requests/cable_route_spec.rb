# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Caso 6 do contrato: o SAPOS nao usa Action Cable, entao o engine nao carrega e
# a rota /cable nao existe.
RSpec.describe "Rota do Action Cable", type: :request do
  it "caso 6: GET /cable nao existe" do
    # No teste a rota que nao existe levanta, em vez de responder 404 (show_exceptions).
    expect { get "/cable" }.to raise_error(ActionController::RoutingError)
  end

  it "caso 6: GET /cable com o pedido de websocket tambem recebe 404" do
    cabecalhos = { "Connection" => "Upgrade", "Upgrade" => "websocket",
                   "Sec-WebSocket-Version" => "13", "Sec-WebSocket-Key" => "x3JJHMbDL1EzLkh9GBhXDw==" }

    expect { get "/cable", headers: cabecalhos }.to raise_error(ActionController::RoutingError)
  end

  it "caso 6: o engine do Action Cable nao esta carregado" do
    expect(defined?(ActionCable::Engine)).to be_nil
  end
end
