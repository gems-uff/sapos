# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O record_select de afiliações busca e ordena por name, coluna que a tabela
# affiliations não tem.
RSpec.describe "Browse de afiliações", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.afiliacao@ic.uff.br", "Adm")
    @affiliation = FactoryBot.create(:affiliation)
  end

  it "a lista de afiliações abre (controle)" do
    get "/affiliation"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(@affiliation.institution.name)
  end

  it "o browse de instituições, com a mesma declaração, abre (controle)" do
    get "/institutions/browse", params: { search: @affiliation.institution.name }, xhr: true
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(@affiliation.institution.name)
  end

  # Sem erro de servidor: consertar a busca ou tirar a rota resolvem igual.
  { "sem termo" => {}, "com termo" => { search: "a" } }.each do |label, query|
    it "o browse de afiliações não responde erro interno #{label}", pending: "issue #820" do
      get "/affiliation/browse", params: query, xhr: true
      expect(response.status).to be < 500
    end
  end
end
