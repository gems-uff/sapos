# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require "net/http"

RSpec.describe "Rede na suite" do
  # Endereco reservado para documentacao (RFC 5737): nao pertence a ninguem.
  let(:de_fora) { "192.0.2.1" }

  {
    "TCPSocket.new" => ->(host) { TCPSocket.new(host, 80, connect_timeout: 1) },
    "TCPSocket.open" => ->(host) { TCPSocket.open(host, 80, connect_timeout: 1) },
    "Socket.tcp" => ->(host) { Socket.tcp(host, 80, connect_timeout: 1) },
    "Socket#connect" => ->(host) { Socket.new(:INET, :STREAM).connect(Addrinfo.tcp(host, 80)) },
    "Socket#connect_nonblock" => ->(host) { Socket.new(:INET, :STREAM).connect_nonblock(Socket.sockaddr_in(80, host)) },
    "Net::HTTP" => ->(host) { Net::HTTP.new(host, 80, nil).tap { |http| http.open_timeout = 1 }.get("/") },
  }.each do |forma, conecta|
    it "#{forma} para fora da maquina falha como rede fora do ar" do
      expect { conecta.call(de_fora) }.to raise_error(Errno::ENETUNREACH, /bloqueada na suite/)
    end
  end

  it "falha pelo nome sem consultar o DNS" do
    expect(Addrinfo).not_to receive(:getaddrinfo)

    expect { Socket.tcp("exemplo.invalid", 80) }.to raise_error(Errno::ENETUNREACH)
    expect { TCPSocket.new("exemplo.invalid", 80) }.to raise_error(Errno::ENETUNREACH)
  end

  # O navegador dos feature specs fala com o servidor da suite por aqui. Sem
  # abrir porta para escutar, que nem todo ambiente deixa: a conexao pode ser
  # recusada pelo sistema (porta fechada), so nao pode ser barrada pela suite.
  it "deixa passar a conexao com a propria maquina" do
    conexoes = [
      -> { TCPSocket.new("127.0.0.1", 9, connect_timeout: 1).close },
      -> { Socket.tcp("localhost", 9, connect_timeout: 1).close },
      -> { Socket.new(:INET, :STREAM).connect(Addrinfo.tcp("127.0.0.1", 9)) },
    ]

    conexoes.each do |conecta|
      conecta.call
    rescue SystemCallError => e
      expect(e.message).not_to include("bloqueada na suite")
    end
  end
end
