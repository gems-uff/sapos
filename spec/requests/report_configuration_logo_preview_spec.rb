# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# #775: ImageUploader#url devolvia caminho relativo, sem "/" inicial, que o
# navegador resolve contra a URL da pagina. O mesmo url alimenta a previa do
# logo e o link que o active_scaffold desenha ao lado do campo de logo.
RSpec.describe "Previa do logo na configuracao de documento", type: :request do
  before(:each) do
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_administrador)], "adm.logo@ic.uff.br", "Adm"
    )
  end

  def logo
    tmp = Tempfile.new(["logo", ".png"])
    tmp.binmode
    tmp.write("0" * 2000)
    tmp.rewind
    Rack::Test::UploadedFile.new(tmp.path, "image/png")
  end

  def criar(text)
    post report_configurations_path, params: {
      record: { text: text, order: "1", x: "100", y: "200", scale: "1", image: logo }
    }
  end

  def configuracao_gravada
    config = ReportConfiguration.new(text: "Cabecalho", order: 1, x: 100, y: 200, scale: 1)
    config.image = logo
    config.save!
    config
  end

  # O endereco que a view entrega a carrierwave_preview como src da imagem.
  def caminho_da_previa
    response.body[/carrierwave_preview\(.*?,\s*"([^"]*)"\s*\);/m, 1]
  end

  # O href do link que o active_scaffold desenha ao lado do campo de logo.
  def href_do_link
    response.body[/carrierwave_controls.*?<a[^>]*href="([^"]*)"/m, 1]
  end

  # Resolve como o navegador: contra a URL da pagina que contem o endereco.
  def resolvido_contra(pagina, endereco)
    URI.join("http://www.example.com#{pagina}", endereco).path
  end

  it "nao pede o logo num endereco sem id quando a configuracao nova e recusada" do
    expect { criar("") }.not_to change(ReportConfiguration, :count)
    expect(response.body).not_to include("report_configurations//logo")
  end

  it "controle: a configuracao gravada com logo usa o id" do
    config = configuracao_gravada
    get edit_report_configuration_path(config)
    expect(response.body).to include("report_configurations/#{config.id}/logo")
  end

  it "controle: a recusa volta o formulario com o logo em cache" do
    criar("")
    expect(response.body).to match(/name="record\[image_cache\]"[^>]*value="[^"]+"/)
  end

  it "aponta a previa para a rota logo quando aberta por endereco direto" do
    config = configuracao_gravada
    edicao = edit_report_configuration_path(config)
    get edicao

    expect(caminho_da_previa).to be_present
    expect(resolvido_contra(edicao, caminho_da_previa))
      .to eq("/report_configurations/#{config.id}/logo")
  end

  it "aponta o link do logo para a rota logo quando aberta por endereco direto" do
    config = configuracao_gravada
    edicao = edit_report_configuration_path(config)
    get edicao

    expect(href_do_link).to be_present
    expect(resolvido_contra(edicao, href_do_link))
      .to eq("/report_configurations/#{config.id}/logo")
  end
end
