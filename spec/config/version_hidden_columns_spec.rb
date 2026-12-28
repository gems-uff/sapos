# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O detalhe da versao, no Log, mostra toda coluna que VersionsHelper nao
# enumera. A coluna nova com nome de segredo falha aqui ate alguem decidir se o
# Log a esconde.
RSpec.describe "Colunas com nome de segredo no Log" do
  nome_de_segredo = /password|token|salt|secret|digest|hash|otp|api_key|credential/i

  # As que o Log pode mostrar, com o motivo.
  conferidas = {
    "medium_hash" => "carrier_wave_files nao tem historico de versoes",
    "reset_password_sent_at" => "so a data em que o link foi pedido",
  }

  it "estao escondidas ou conferidas" do
    colunas = Rails.root.join("db/schema.rb").read.scan(/^ +t\.\w+ "(\w+)"/).flatten.uniq
    suspeitas = colunas.grep(nome_de_segredo)
    # Controle: a leitura do esquema encontra as colunas.
    expect(suspeitas).to include("encrypted_password", "medium_hash")

    sem_decisao = suspeitas - VersionsHelper::HIDDEN_ATTRIBUTES - conferidas.keys
    expect(sem_decisao).to be_empty, <<~TEXTO
      Colunas com nome de segredo que o Log mostraria: #{sem_decisao.join(", ")}.
      Se a coluna da acesso a alguma coisa, ponha o nome em
      VersionsHelper::HIDDEN_CREDENTIALS (app/helpers/versions_helper.rb). Se nao,
      ponha em `conferidas`, neste arquivo, com o motivo.
    TEXTO
  end
end
