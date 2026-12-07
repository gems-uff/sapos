# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# A mensagem que o Devise escolhe para a falha do login: so o convite pendente
# e trocado; o resto fica com os modulos (com config.paranoid ligado eles ja
# devolvem :invalid, e este exemplo desliga-o para ver que o super vale).
RSpec.describe User, "#unauthenticated_message", type: :model do
  let(:usuario) { User.new(email: "msg@user.test", name: "Msg") }

  it "caso 2, linha 8: convite pendente falha como senha errada, nao como convidada" do
    allow(usuario).to receive(:block_from_invitation?).and_return(true)

    expect(usuario.unauthenticated_message).to eq(:invalid)
  end

  it "controle: sem convite pendente e fora do modo paranoico, a conta bloqueada segue com o super do Devise" do
    allow(Devise).to receive(:paranoid).and_return(false)
    allow(usuario).to receive(:block_from_invitation?).and_return(false)
    allow(usuario).to receive(:access_locked?).and_return(true)

    expect(usuario.unauthenticated_message).to eq(:locked)
  end

  it "controle: o modulo do convite devolve :invited, que o SAPOS troca" do
    allow(usuario).to receive(:block_from_invitation?).and_return(true)

    expect(usuario.method(:unauthenticated_message).super_method.call).to eq(:invited)
  end
end
