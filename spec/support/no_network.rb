# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "socket"
require "ipaddr"

# Nenhuma conexao TCP aberta pelo Ruby sai da maquina durante a suite. O teste
# (ou o mutante) que perde o cliente falso falha na hora, em vez de depender da
# rede ou esperar o tempo dela estourar.
#
# O erro e um SystemCallError, o mesmo de uma rede fora do ar: o rescue de quem
# trata falha de rede o pega, como pegaria em producao. O endereco local passa:
# e por ele que o Capybara e o driver do navegador conversam. O mysql2 conecta
# pela biblioteca em C e nao passa por aqui, entao o banco pode estar em outra
# maquina.
module NoNetwork
  def self.confere!(host)
    return if local?(host)

    raise Errno::ENETUNREACH, "conexao com #{host} bloqueada na suite (spec/support/no_network.rb)"
  end

  def self.confere_endereco!(endereco)
    endereco = Addrinfo.new(endereco) unless endereco.is_a?(Addrinfo)
    confere!(endereco.ip_address) if endereco.ip?
  end

  # O nome que nao e localhost conta como de fora sem consulta ao DNS, que ja
  # seria sair para a rede.
  def self.local?(host)
    return true if host.nil? || ["", "localhost", "0.0.0.0", "::"].include?(host)

    IPAddr.new(host).loopback?
  rescue IPAddr::Error
    false
  end

  module NoTCPSocket
    def initialize(host, ...)
      NoNetwork.confere!(host)
      super
    end
  end

  module NoSocketTcp
    def tcp(host, ...)
      NoNetwork.confere!(host)
      super
    end
  end

  module NoSocket
    def connect(endereco)
      NoNetwork.confere_endereco!(endereco)
      super
    end

    def connect_nonblock(endereco, ...)
      NoNetwork.confere_endereco!(endereco)
      super
    end
  end
end

TCPSocket.prepend(NoNetwork::NoTCPSocket)
Socket.singleton_class.prepend(NoNetwork::NoSocketTcp)
Socket.prepend(NoNetwork::NoSocket)
