# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A lista de versões ordena por created_at, que guarda até o segundo, e desempata
# pelo id: uma gravação que altera vários registros cria várias versões no mesmo
# segundo.
RSpec.describe "Ordem da lista de versões", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-versoes-ordem@ic.uff.br", "Adm")
  end

  # Uma versão por data, na ordem dada; o id cresce nessa ordem. As datas ficam
  # no futuro para as versões abrirem a lista, à frente das que o próprio
  # exemplo gera.
  def criar_versoes(datas)
    datas.map do |data|
      Version.create!(item_type: "Country", item_id: 1, event: "update", created_at: data).id
    end
  end

  # Os ids da lista, na ordem da tela.
  def listar(ids, **params)
    get versions_path, params: params
    expect(response).to have_http_status(:ok)
    linhas = Nokogiri::HTML(response.body).css("tr.record[data-refresh]").map { |linha| linha["data-refresh"].to_i }
    linhas & ids
  end

  it "traz primeiro a de data mais recente, seja qual for o id (controle)" do
    base = Time.zone.local(2099, 1, 1, 12)
    primeira, segunda, terceira = criar_versoes([base + 1.second, base + 2.seconds, base])
    expect(listar([primeira, segunda, terceira])).to eq([segunda, primeira, terceira])
  end

  it "traz primeiro a mais nova entre as do mesmo segundo" do
    ids = criar_versoes([Time.zone.local(2099, 1, 1, 12)] * 5)
    expect(listar(ids)).to eq(ids.reverse)
  end

  it "mantém essa ordem de uma página para a outra" do
    ids = criar_versoes([Time.zone.local(2099, 1, 1, 12)] * 6)
    paginas = [1, 2, 3].map { |pagina| listar(ids, limit: 2, page: pagina) }
    expect(paginas).to eq(ids.reverse.each_slice(2).to_a)
  end

  # O cabeçalho da coluna alterna a ordem da data, e o desempate a acompanha.
  it "desempata também na ordem pedida pelo cabeçalho da data" do
    ids = criar_versoes([Time.zone.local(2099, 1, 1, 12)] * 5)
    expect(listar(ids, sort: "created_at", sort_direction: "ASC")).to eq(ids)
    expect(listar(ids, sort: "created_at", sort_direction: "DESC")).to eq(ids.reverse)
  end
end
