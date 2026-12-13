# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Caso 2, linha 16: a senha que o administrador grava na tela de Usuarios
# desbloqueia a conta, como a troca de senha pela recuperacao. Sem senha nova,
# a gravacao nao desbloqueia.
RSpec.describe "Senha gravada na tela de Usuarios e bloqueio da conta", type: :request do
  SENHA_ANTIGA = "A1b2c3d4!"
  SENHA_NOVA = "Z9y8x7w6!"

  before(:each) do
    @papel = %i[administrador desconhecido].index_with { |nome| FactoryBot.create(:"role_#{nome}") }
    @administrador = create_confirmed_user([@papel[:administrador]], "adm@desbloqueio.test", "Administrador", SENHA_ANTIGA)
    @usuario = create_confirmed_user([@papel[:desconhecido]], "conta@desbloqueio.test", "Conta", SENHA_ANTIGA)
  end

  def gravar(**record)
    sign_in @administrador
    patch user_path(@usuario), params: { record: { roles: [@papel[:desconhecido].id] }.merge(record) }
    sign_out @administrador
  end

  def entrar(senha)
    post "/users/sign_in", params: { user: { email: "conta@desbloqueio.test", password: senha } }
  end

  it "caso 2, linha 16: a conta bloqueada desbloqueia, e a senha nova entra" do
    @usuario.update_columns(failed_attempts: 10, unlock_token: "token-do-email")
    @usuario.lock_access!(send_instructions: false)

    gravar(password: SENHA_NOVA, password_confirmation: SENHA_NOVA)

    expect(@usuario.reload.access_locked?).to be(false)
    expect(@usuario.failed_attempts).to eq(0)
    expect(@usuario.unlock_token).to be_nil
    entrar(SENHA_NOVA)
    expect(response).to redirect_to("/")
  end

  it "controle: gravar a conta bloqueada sem senha nova nao a desbloqueia" do
    @usuario.lock_access!(send_instructions: false)

    gravar(name: "Conta Renomeada")

    expect(@usuario.reload.name).to eq("Conta Renomeada")
    expect(@usuario.access_locked?).to be(true)
    entrar(SENHA_ANTIGA)
    expect(response).not_to be_redirect
    expect(flash[:alert]).to eq(I18n.t("devise.failure.invalid"))
  end

  it "controle: na conta desbloqueada, a senha nova entra" do
    gravar(password: SENHA_NOVA, password_confirmation: SENHA_NOVA)

    entrar(SENHA_NOVA)
    expect(response).to redirect_to("/")
  end
end
