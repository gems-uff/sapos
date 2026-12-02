# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O Duplicar da configuracao de relatorio grava a copia direto (POST), e a gem
# active_scaffold_duplicate, quando a copia e recusada, so mostra o flash, que
# vem vazio: a tela nao dizia nada e a copia nao aparecia. A copia leva os bytes
# do logo como envio novo, e um logo gravado acima do limite e recusado; quem
# duplica precisa saber por que, para trocar o logo e duplicar de novo.
RSpec.describe "Duplicar configuracao de relatorio", type: :request do
  before(:each) do
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_administrador)], "adm.duplicar@ic.uff.br", "Adm"
    )
  end

  def configuracao_com_logo(bytes)
    tmp = Tempfile.new(["logo", ".png"])
    tmp.binmode
    tmp.write("0" * bytes)
    tmp.rewind
    config = ReportConfiguration.new(text: "Cabecalho", order: 1, x: 100, y: 200, scale: 1)
    config.image = Rack::Test::UploadedFile.new(tmp.path, "image/png")
    config.save!(validate: false)
    config
  end

  let(:mensagem) { "não pode ser maior do que 15MB" }

  it "diz o motivo quando a copia e recusada" do
    original = configuracao_com_logo(16.megabytes)

    expect {
      post duplicate_report_configuration_path(original), xhr: true
    }.not_to change(ReportConfiguration, :count)

    expect(response.body).to include(mensagem)
  end

  it "diz o motivo tambem sem JavaScript" do
    original = configuracao_com_logo(16.megabytes)

    post duplicate_report_configuration_path(original)
    follow_redirect!

    expect(response.body).to include(mensagem)
  end

  # Controle: com o logo dentro do limite a copia e gravada, sem erro.
  it "grava a copia com o logo dentro do limite" do
    original = configuracao_com_logo(512.kilobytes)

    expect {
      post duplicate_report_configuration_path(original), xhr: true
    }.to change(ReportConfiguration, :count).by(1)

    expect(response.body).not_to include(mensagem)
  end
end
