# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A lista de professores ganha uma coluna de pontos por nivel marcado com
# show_advisements_points_in_list. As colunas moram na configuracao da classe,
# que o active_scaffold congela; o controller a remonta quando os niveis ou
# suas siglas mudam, sem esperar o processo reiniciar.
RSpec.describe "Colunas de pontos por nivel na lista de professores", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm_niveis@ic.uff.br", "Adm")
    FactoryBot.create(:professor, name: "Professora Teste")
    get professors_path
  end

  def cabecalhos
    Nokogiri::HTML(response.body).css("tr th").map { |th| th.text.strip }
  end

  # Controle: a lista abre de novo depois de o nivel ser marcado.
  it "continua abrindo a lista depois de marcar um nivel" do
    FactoryBot.create(:level, show_advisements_points_in_list: true,
      short_name_showed_in_list_header: "NivelNovo")

    get professors_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Professora Teste")
  end

  it "mostra a coluna do nivel marcado depois de a lista ter sido aberta" do
    FactoryBot.create(:level, show_advisements_points_in_list: true,
      short_name_showed_in_list_header: "NivelNovo")

    get professors_path

    expect(cabecalhos).to include("NivelNovo")
  end

  it "usa o nome do nivel no cabecalho quando a sigla esta vazia" do
    FactoryBot.create(:level, name: "NivelSemSigla",
      show_advisements_points_in_list: true,
      short_name_showed_in_list_header: nil)

    get professors_path

    expect(cabecalhos).to include("NivelSemSigla")
  end

  it "troca o cabecalho quando a sigla do nivel muda" do
    level = FactoryBot.create(:level, show_advisements_points_in_list: true,
      short_name_showed_in_list_header: "Antiga")
    get professors_path

    level.update!(short_name_showed_in_list_header: "Nova")
    get professors_path

    expect(cabecalhos).to include("Nova")
    expect(cabecalhos).not_to include("Antiga")
  end
end
