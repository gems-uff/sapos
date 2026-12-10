# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O record_select de alocacoes de bolsa, usado no formulario de suspensao de
# bolsa, nunca era aberto (#720): o browse passa pelo record_select_includes do
# controller.
RSpec.describe "Browse de alocacoes de bolsa", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.bolsa.browse@ic.uff.br", "Adm")
  end

  it "lista cada alocacao pelo rotulo, com o id no item" do
    alocacao = FactoryBot.create(:scholarship_duration)

    get browse_scholarship_durations_path, xhr: true

    expect(response).to have_http_status(:ok)
    item = Nokogiri::HTML(response.body).at_css("li#rs#{alocacao.id}")
    expect(item.text.strip).to eq(alocacao.to_label)
  end

  def itens_da_busca(termo)
    get browse_scholarship_durations_path, params: { search: termo }, xhr: true

    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body).css("li.record").map { |item| item["id"] }
  end

  def criar_alocacao(matricula, bolsa)
    FactoryBot.create(
      :scholarship_duration,
      enrollment: FactoryBot.create(:enrollment, enrollment_number: matricula),
      scholarship: FactoryBot.create(:scholarship, scholarship_number: bolsa)
    )
  end

  it "responde a busca com termo" do
    FactoryBot.create(:scholarship_duration)

    get browse_scholarship_durations_path, params: { search: "a" }, xhr: true

    expect(response).to have_http_status(:ok)
  end

  it "filtra pelo numero de matricula" do
    alfa = criar_alocacao("MAT-ALFA", "BOLSA-UM")
    criar_alocacao("MAT-BETA", "BOLSA-DOIS")

    expect(itens_da_busca("ALFA")).to eq(["rs#{alfa.id}"])
  end

  it "filtra pelo codigo da bolsa" do
    criar_alocacao("MAT-ALFA", "BOLSA-UM")
    beta = criar_alocacao("MAT-BETA", "BOLSA-DOIS")

    expect(itens_da_busca("DOIS")).to eq(["rs#{beta.id}"])
  end
end
