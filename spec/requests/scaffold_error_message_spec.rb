# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A mensagem que o active_scaffold mostra quando um pedido feito por JavaScript
# falha já vem escondida na lista e no formulário aberto em página inteira; o
# active_scaffold.js só a exibe, e tira o trecho .error-500 quando a resposta
# não é 5xx. Sem a tradução, a gem mostra o nome da chave em inglês ("Internal
# Error"), que é o que veria quem salva a condição de formulário com o modo
# "Nenhuma" (spec/requests/scaffold_update_without_record_spec.rb).
RSpec.describe "Mensagem de erro de pedido do scaffold", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.mensagem@ic.uff.br", "Adm")
  end

  # O texto da mensagem, sem o link de fechar.
  def server_error
    message = Nokogiri::HTML(response.body).at_css("p.server-error")
    message.css("a.close").remove
    message.text.squish
  end

  it "sai em português na lista, com o trecho do erro interno" do
    get "/countries"

    expect(server_error).to eq("Não foi possível concluir a operação (código 500, erro interno)")
  end

  it "sai em português no formulário aberto em página inteira" do
    get "/form_conditions/new"

    expect(server_error).to eq("Não foi possível concluir a operação")
  end
end
