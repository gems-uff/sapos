# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Coordenação e secretaria gerenciam disciplinas, áreas e linhas de pesquisa, e
# ligam o professor à área e à linha dele. A ligação da disciplina
# (CourseResearchArea e CourseResearchLine) não está em lista nenhuma do
# Ability: o formulário da disciplina sai com os dois subformulários vazios, o
# active_scaffold descarta sem aviso a ligação nova e lê o subformulário vazio
# como "tirar todas": salvar a disciplina apaga as que ela tinha.
RSpec.describe "Área e linha de pesquisa da disciplina, por papel", type: :request do
  before(:each) do
    @area = FactoryBot.create(:research_area)
    @line = FactoryBot.create(:research_line, research_area: @area)
    @course = FactoryBot.create(:course, name: "Disciplina")
  end

  def sign_in_as(role)
    sign_in create_confirmed_user([FactoryBot.create(role)], "disciplina.area@ic.uff.br", "Gestao")
  end

  def link_area
    put course_path(@course), params: { record: {
      name: "Disciplina Alterada",
      course_research_areas: { "1000" => { research_area: @area.id.to_s } },
    } }
    expect(response).to have_http_status(:found)
    expect(@course.reload.name).to eq("Disciplina Alterada")
  end

  # A linha só entra em disciplina que já tem a área dela.
  def link_line
    link = FactoryBot.create(:course_research_area, course: @course, research_area: @area)
    put course_path(@course), params: { record: {
      name: "Disciplina Alterada",
      course_research_areas: { link.id.to_s => { id: link.id.to_s, research_area: @area.id.to_s } },
      course_research_lines: { "1001" => { research_line: @line.id.to_s } },
    } }
    expect(response).to have_http_status(:found)
    expect(@course.reload.name).to eq("Disciplina Alterada")
  end

  # Troca só o nome e devolve os campos escondidos que a página desenhou: o
  # marcador de cada subformulário e o id de cada linha dele.
  def rename_through_the_page
    area_link = FactoryBot.create(:course_research_area, course: @course, research_area: @area)
    line_link = FactoryBot.create(:course_research_line, course: @course.reload, research_line: @line)
    get edit_course_path(@course)
    fields = Nokogiri::HTML(response.body)
      .css("input[type=hidden][name^='record[course_research_']:not([disabled])")
      .map { |input| [input["name"], input["value"]] }
    expect(fields).to include(["record[course_research_areas][0]", ""], ["record[course_research_lines][0]", ""])

    put course_path(@course), params: URI.encode_www_form(fields + [["record[name]", "Disciplina Alterada"]])
    expect(@course.reload.name).to eq("Disciplina Alterada")
    [CourseResearchArea.where(id: area_link.id), CourseResearchLine.where(id: line_link.id)].map(&:count)
  end

  it "o administrador salva a disciplina, e as ligações ficam (controle)" do
    sign_in_as(:role_administrador)
    expect(rename_through_the_page).to eq([1, 1])
  end

  it "o administrador liga a disciplina à área (controle)" do
    sign_in_as(:role_administrador)
    link_area
    expect(@course.research_areas).to eq([@area])
  end

  it "o administrador liga a disciplina à linha (controle)" do
    sign_in_as(:role_administrador)
    link_line
    expect(@course.research_lines).to eq([@line])
  end

  %i[role_coordenacao role_secretaria].each do |role|
    it "#{role} liga o professor à área (controle)" do
      sign_in_as(role)
      professor = FactoryBot.create(:professor)
      put professor_path(professor), params: { record: {
        name: professor.name,
        professor_research_areas: { "1000" => { research_area: @area.id.to_s } },
      } }
      expect(professor.reload.research_areas).to eq([@area])
    end

    it "#{role} salva a disciplina, e as ligações ficam", pending: "issue #815" do
      sign_in_as(role)
      expect(rename_through_the_page).to eq([1, 1])
    end

    it "#{role} liga a disciplina à área", pending: "issue #815" do
      sign_in_as(role)
      link_area
      expect(@course.research_areas).to eq([@area])
    end

    it "#{role} liga a disciplina à linha", pending: "issue #815" do
      sign_in_as(role)
      link_line
      expect(@course.research_lines).to eq([@line])
    end
  end
end
