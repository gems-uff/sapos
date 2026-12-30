# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A versão guarda só o id de quem fez a mudança. Depois que o usuário é
# removido, VersionsHelper#user_column ainda o procura com User.find, e tanto a
# lista quanto o detalhe do Log respondem erro.
RSpec.describe "Log com versao de autor removido", type: :request do
  before(:each) do
    @administrador = create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-log@ic.uff.br", "Adm")
    @autor = create_confirmed_user([], "autor-log@ic.uff.br", "Autor da Mudanca")
    @pais = PaperTrail.request(whodunnit: @autor.id.to_s) { FactoryBot.create(:country, name: "Pais do Autor") }
    @versao = Version.find_by!(item_type: "Country", item_id: @pais.id)
    sign_in @administrador
  end

  def remover_o_autor
    @autor.destroy!
    expect(User.exists?(@autor.id)).to be(false)
  end

  telas = {
    "a lista" => -> { get versions_path },
    "o detalhe" => -> { get version_path(@versao) },
  }

  telas.each do |nome, abrir|
    # Controle: enquanto o autor existe, a tela abre com o nome dele.
    it "#{nome} mostra o autor que ainda existe" do
      instance_exec(&abrir)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Autor da Mudanca")
    end

    it "#{nome} abre depois que o autor foi removido", pending: "issue #835" do
      remover_o_autor

      instance_exec(&abrir)

      expect(response).to have_http_status(:ok)
    end
  end
end
