# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Coordenação e secretaria gerenciam disciplinas, áreas e linhas de pesquisa, e
# ligam tanto o professor quanto a disciplina à área e à linha. O professor lê
# as ligações da disciplina, e o aluno não tem acesso a elas. Sem permissão
# sobre a ligação (CourseResearchArea e CourseResearchLine), o formulário da
# disciplina sairia com os dois subformulários vazios, e o active_scaffold lê o
# subformulário vazio como "tirar todas": salvar apagaria as que ela tem.
RSpec.describe "Área e linha de pesquisa da disciplina, por papel", type: :request do
  before(:each) do
    @area = FactoryBot.create(:research_area)
    @line = FactoryBot.create(:research_line, research_area: @area)
    @course = FactoryBot.create(:course, name: "Disciplina")
  end

  def sign_in_as(role, **link)
    sign_in create_confirmed_user([FactoryBot.create(role)], "disciplina.area@ic.uff.br", "Usuario", **link)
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

  def link_both
    [FactoryBot.create(:course_research_area, course: @course, research_area: @area),
     FactoryBot.create(:course_research_line, course: @course.reload, research_line: @line)]
  end

  # A recusa do cancancan sobe inteira fora de IP local (RouteProbe::REMOTE_ADDR)
  def outcome(verb, path, params = {})
    process(verb, path, params: params, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR })
    :allowed
  rescue CanCan::AccessDenied
    :denied
  end

  # Troca só o nome e devolve os campos escondidos que a página desenhou: o
  # marcador de cada subformulário e o id de cada linha dele.
  def rename_through_the_page
    area_link, line_link = link_both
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

    it "#{role} salva a disciplina, e as ligações ficam" do
      sign_in_as(role)
      expect(rename_through_the_page).to eq([1, 1])
    end

    it "#{role} liga a disciplina à área" do
      sign_in_as(role)
      link_area
      expect(@course.research_areas).to eq([@area])
    end

    it "#{role} liga a disciplina à linha" do
      sign_in_as(role)
      link_line
      expect(@course.research_lines).to eq([@line])
    end

    it "#{role} vê no formulário as ligações da disciplina" do
      sign_in_as(role)
      ids = link_both.map(&:id)
      get edit_course_path(@course)
      rows = Nokogiri::HTML(response.body).css("input[name$='[id]']").map { |input| [input["name"], input["value"]] }
      expect(rows).to include(
        ["record[course_research_areas][#{ids[0]}][id]", ids[0].to_s],
        ["record[course_research_lines][#{ids[1]}][id]", ids[1].to_s]
      )
    end

    it "#{role} tira da disciplina a linha, e a área fica" do
      sign_in_as(role)
      area_link, _line_link = link_both
      put course_path(@course), params: { record: {
        name: @course.name,
        course_research_areas: { "0" => "", area_link.id.to_s => { id: area_link.id.to_s, research_area: @area.id.to_s } },
        course_research_lines: { "0" => "" },
      } }
      expect(response).to have_http_status(:found)
      expect([@course.reload.research_areas.to_a, @course.research_lines.to_a]).to eq([[@area], []])
    end
  end

  describe "para quem não gerencia disciplinas" do
    before(:each) { @area_link, @line_link = link_both }

    # As escritas ao alcance da URL: pela disciplina e pela rota de cada ligação.
    writes = {
      "pela disciplina" => -> { [:put, course_path(@course), { record: { name: "Trocada", course_research_areas: { "0" => "" } } }] },
      "criando a área" => -> { [:post, course_research_areas_path, { record: { course: @course.id, research_area: @area.id } }] },
      "criando a linha" => -> { [:post, course_research_lines_path, { record: { course: @course.id, research_line: @line.id } }] },
      "alterando a área" => -> { [:put, course_research_area_path(@area_link), { record: { research_area: @area.id } }] },
      "alterando a linha" => -> { [:put, course_research_line_path(@line_link), { record: { research_line: @line.id } }] },
      "excluindo a área" => -> { [:delete, course_research_area_path(@area_link)] },
      "excluindo a linha" => -> { [:delete, course_research_line_path(@line_link)] },
    }

    it "o professor lê as ligações" do
      sign_in_as(:role_professor, professor: FactoryBot.create(:professor))
      { course_research_area_path(@area_link) => @area.name, course_research_line_path(@line_link) => @line.name }
        .each do |path, name|
          get path
          expect(response).to have_http_status(:ok)
          expect(response.body).to include(name)
        end
    end

    {
      "a lista das áreas" => -> { course_research_areas_path },
      "a lista das linhas" => -> { course_research_lines_path },
      "a ficha da área" => -> { course_research_area_path(@area_link) },
      "a ficha da linha" => -> { course_research_line_path(@line_link) },
    }.each do |screen, path|
      it "o aluno não abre #{screen}" do
        sign_in_as(:role_aluno, student: FactoryBot.create(:student))
        expect(outcome(:get, instance_exec(&path))).to eq(:denied)
      end
    end

    { role_professor: :professor, role_aluno: :student }.each do |role, link|
      writes.each do |way, request|
        it "#{role} não altera as ligações #{way}" do
          sign_in_as(role, link => FactoryBot.create(link))
          expect(outcome(*instance_exec(&request))).to eq(:denied)
          expect(CourseResearchArea.pluck(:id)).to eq([@area_link.id])
          expect(CourseResearchLine.pluck(:id)).to eq([@line_link.id])
        end
      end
    end
  end
end
