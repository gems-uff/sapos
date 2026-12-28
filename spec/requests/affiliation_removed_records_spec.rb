# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Nenhum cadastro oferece a lista de registros removidos que a gem acrescenta
# aos modelos com histórico, e Afiliações segue os demais.
RSpec.describe "Afiliações sem a lista de registros removidos", type: :request do
  before(:each) { @affiliation = FactoryBot.create(:affiliation) }

  {
    "administrador" => :role_administrador, "coordenação" => :role_coordenacao,
    "secretaria" => :role_secretaria, "professor" => :role_professor
  }.each do |nome, papel|
    it "#{nome} vê a lista de afiliações, sem o link dos removidos" do
      vinculo = papel == :role_professor ? { professor: FactoryBot.create(:professor) } : {}
      sign_in create_confirmed_user([FactoryBot.create(papel)], "#{papel}@ic.uff.br", "Usuario", **vinculo)
      get affiliation_index_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(@affiliation.institution.name)
      expect(Nokogiri::HTML(response.body).css("a[href*='#{deleted_affiliation_index_path}']")).to be_empty
    end
  end

  it "a lista dos removidos não existe" do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.removidos@ic.uff.br", "Adm")

    expect { get deleted_affiliation_index_path, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR } }
      .to raise_error(AbstractController::ActionNotFound)
  end
end
