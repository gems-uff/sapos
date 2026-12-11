# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# #775: a previa do logo recebe de ImageUploader#url um caminho sem "/"
# inicial, que o navegador resolve contra a URL da pagina que o contem. Aberta
# por endereco direto (/report_configurations/<id>/edit), ele resolve para um
# caminho que nao e rota.
RSpec.describe "Previa do logo da Configuracao de Documento", type: :request do
  def remoto
    { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
  end

  # O caminho que a view entrega a carrierwave_preview como src da imagem.
  def caminho_da_previa
    response.body[/carrierwave_preview\(.*?,\s*"([^"]*)"\s*\);/m, 1]
  end

  # Resolve como o navegador: contra a URL da pagina que contem a imagem.
  def resolvido_contra(pagina)
    URI.join("http://www.example.com#{pagina}", caminho_da_previa).path
  end

  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "logo-admin@example.com")
    @config = FactoryBot.create(
      :report_configuration,
      x: 0, y: 0, scale: 1, order: 1,
      image: File.open(Rails.root.join("spec/fixtures/user.png"))
    )
  end

  # Controle, sem pending: o cenario monta, ha logo e a rota logo o serve.
  it "serve o logo na rota logo" do
    get "/report_configurations/#{@config.id}/logo", env: remoto

    expect(response).to have_http_status(:ok)
    expect(response.body.b).to eq(File.binread(Rails.root.join("spec/fixtures/user.png")))
  end

  # Reproducao: edicao aberta por endereco direto.
  it "aponta para a rota logo quando aberta por endereco direto" do
    get "/report_configurations/#{@config.id}/edit", env: remoto

    expect(caminho_da_previa).to be_present
    expect(resolvido_contra("/report_configurations/#{@config.id}/edit"))
      .to eq("/report_configurations/#{@config.id}/logo")
  end
end
