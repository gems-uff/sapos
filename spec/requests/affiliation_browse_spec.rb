# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Afiliação, área e linha de pesquisa do professor e curso do aluno não têm
# seletor (record_select): nenhum campo os escolhe. Quem os abriria é o
# "Adicionar Existente", que o active_scaffold põe no rodapé do subformulário
# quando há no banco linha sem o registro pai. Sem seletor, a gem o trocaria por
# um select com essas linhas, e o rótulo da área de pesquisa não aceita a linha
# sem pai. Por isso subformulário de coleção não o tem
# (config/initializers/active_scaffold_add_existing.rb).
RSpec.describe "Linhas sem seletor nos subformulários", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.afiliacao@ic.uff.br", "Adm")
    @professor = FactoryBot.create(:professor)
    @affiliation = FactoryBot.create(:affiliation, professor: @professor)
    @area = FactoryBot.create(:research_area)
    @professor_area = FactoryBot.create(:professor_research_area, professor: @professor, research_area: @area)
  end

  it "a lista de afiliações abre (controle)" do
    get "/affiliation"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(@affiliation.institution.name)
  end

  it "o browse de instituições abre (controle)" do
    get "/institutions/browse", params: { search: @affiliation.institution.name }, xhr: true
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(@affiliation.institution.name)
  end

  %w[affiliation professor_research_areas professor_research_lines student_majors].each do |scaffold|
    it "não há seletor em /#{scaffold}/browse" do
      get "/#{scaffold}/browse", params: { search: "a" }, xhr: true
      expect(response).to have_http_status(:not_found)
    end
  end

  # Sem validação, como a linha antiga que está no banco.
  def create_orphan(model, attributes)
    model.insert_all!([attributes.merge(created_at: Time.current, updated_at: Time.current)])
  end

  # O formulário abre com o link da linha nova em cada subformulário, e sem
  # oferecer linha existente, por link nem por select.
  def expect_only_new_rows(path, associations)
    get path
    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    associations.each do |association|
      expect(page.css("a.as_create_another[href*='child_association=#{association}']").size).to eq(1)
    end
    expect(page.css("select[name='associated_id']")).to be_empty
    expect(page.text).not_to include("Adicionar Existente")
  end

  def expect_forms_with_only_new_rows
    subforms = %w[affiliations professor_research_areas professor_research_lines]
    expect_only_new_rows(edit_professor_path(@professor), subforms)
    expect_only_new_rows(new_professor_path, subforms)
    expect_only_new_rows(edit_research_area_path(@area), %w[professor_research_areas])
    expect_only_new_rows(new_research_area_path, %w[professor_research_areas])
  end

  it "os formulários só acrescentam linha nova, sem linha órfã no banco (controle)" do
    expect_forms_with_only_new_rows
  end

  it "os formulários só acrescentam linha nova, com área de pesquisa sem professor" do
    create_orphan(ProfessorResearchArea, research_area_id: @area.id)
    expect_only_new_rows(edit_professor_path(@professor), %w[professor_research_areas])
    expect_only_new_rows(new_professor_path, %w[professor_research_areas])
  end

  it "os formulários só acrescentam linha nova, com afiliação sem professor" do
    create_orphan(Affiliation, institution_id: @affiliation.institution_id, start_date: Date.current)
    expect_only_new_rows(edit_professor_path(@professor), %w[affiliations])
    expect_only_new_rows(new_professor_path, %w[affiliations])
  end

  it "os formulários só acrescentam linha nova, com professor sem área de pesquisa" do
    create_orphan(ProfessorResearchArea, professor_id: @professor.id)
    expect_only_new_rows(edit_research_area_path(@area), %w[professor_research_areas])
    expect_only_new_rows(new_research_area_path, %w[professor_research_areas])
  end
end
