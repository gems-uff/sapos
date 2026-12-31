# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A mesma regra do professor (professor_research_area_removal_spec.rb): a linha
# de pesquisa da disciplina tem de ser de uma área dela, e nenhuma tela que mexe
# na área pode deixar a linha para trás.
RSpec.describe "Área de pesquisa da disciplina com linha ligada a ela", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.area@ic.uff.br", "Adm")
    @course = FactoryBot.create(:course, name: "Disciplina")
    @area = FactoryBot.create(:research_area, name: "Banco de Dados")
    @other_area = FactoryBot.create(:research_area)
    @course_area = FactoryBot.create(:course_research_area, course: @course, research_area: @area)
  end

  def link_line
    @line = FactoryBot.create(:research_line, name: "Dados Abertos", research_area: @area)
    @course_line = FactoryBot.create(
      :course_research_line, course: Course.find(@course.id), research_line: @line
    )
  end

  def lines_without_area
    course = Course.find(@course.id)
    course.research_lines.reject { |line| course.research_areas.include?(line.research_area) }
  end

  # O que o formulário da disciplina envia: as linhas dos dois subformulários.
  def save_course(name, areas:, lines: {
    @course_line.id.to_s => { id: @course_line.id.to_s, research_line: @line.id.to_s },
  })
    put course_path(@course), params: { record: {
      name: name, course_research_areas: areas, course_research_lines: lines,
    } }
  end

  it "a disciplina com a área e a linha é gravada (controle)" do
    link_line
    save_course("Nome Novo", areas: {
      @course_area.id.to_s => { id: @course_area.id.to_s, research_area: @area.id.to_s },
    })
    expect(@course.reload.name).to eq("Nome Novo")
  end

  it "a área sem linha ligada sai da disciplina (controle)" do
    delete course_research_area_path(@course_area)
    expect(@course.reload.research_areas).to be_empty
  end

  it "a área sem linha ligada troca por outra (controle)" do
    put course_research_area_path(@course_area), params: { record: {
      course: @course.id.to_s, research_area: @other_area.id.to_s,
    } }
    expect(@course.reload.research_areas).to eq([@other_area])
  end

  it "a linha que nenhuma disciplina usa muda de área (controle)" do
    line = FactoryBot.create(:research_line, research_area: @area)
    put research_line_path(line), params: { record: { name: line.name, research_area: @other_area.id.to_s } }
    expect(line.reload.research_area).to eq(@other_area)
  end

  describe "não deixa a disciplina com a linha sem a área" do
    before(:each) { link_line }

    it "ao apagar a área da disciplina" do
      delete course_research_area_path(@course_area), xhr: true
      expect(lines_without_area).to be_empty
      expect(@course.reload.research_areas).to eq([@area])
      expect(response.body).to include(
        "Não é possível tirar a área de pesquisa Banco de Dados de Disciplina", "Dados Abertos"
      )
    end

    it "ao trocar a área da disciplina por outra" do
      put course_research_area_path(@course_area), params: { record: {
        course: @course.id.to_s, research_area: @other_area.id.to_s,
      } }
      expect(lines_without_area).to be_empty
      expect(@course.reload.research_areas).to eq([@area])
      expect(response.body).to include("Não é possível tirar a área de pesquisa Banco de Dados de Disciplina")
    end

    it "ao passar a área para outra disciplina" do
      other_course = FactoryBot.create(:course)
      put course_research_area_path(@course_area), params: { record: {
        course: other_course.id.to_s, research_area: @area.id.to_s,
      } }
      expect(lines_without_area).to be_empty
      expect(@course.reload.research_areas).to eq([@area])
    end

    it "ao trocar a área no formulário da disciplina" do
      save_course("Nome Novo", areas: {
        @course_area.id.to_s => { id: @course_area.id.to_s, research_area: @other_area.id.to_s },
      })
      expect(lines_without_area).to be_empty
      expect(@course.reload.name).to eq("Disciplina")
    end

    it "ao tirar a área no formulário da disciplina" do
      save_course("Nome Novo", areas: { "0" => "" })
      expect(lines_without_area).to be_empty
      expect(@course.reload.name).to eq("Disciplina")
      expect(response.body).to include("Não é possível tirar a área de pesquisa Banco de Dados de Disciplina")
    end

    it "ao mudar a área da linha" do
      put research_line_path(@line), params: { record: {
        name: @line.name, research_area: @other_area.id.to_s,
      } }
      expect(lines_without_area).to be_empty
      expect(@line.reload.research_area).to eq(@area)
      expect(response.body).to include("não pode mudar", "Disciplina")
    end
  end

  describe "continua aceitando" do
    before(:each) { link_line }

    it "tirar a área e a linha no mesmo envio da disciplina" do
      save_course("Nome Novo", areas: { "0" => "" }, lines: { "0" => "" })
      expect(@course.reload.name).to eq("Nome Novo")
      expect([@course.research_areas, @course.research_lines]).to all(be_empty)
    end

    it "excluir a disciplina" do
      delete course_path(@course)
      expect(Course.exists?(@course.id)).to be(false)
      expect([CourseResearchArea.count, CourseResearchLine.count]).to eq([0, 0])
    end

    it "excluir a área, com a linha dela" do
      delete research_area_path(@area)
      expect(ResearchArea.exists?(@area.id)).to be(false)
      expect([ResearchLine.count, CourseResearchArea.count, CourseResearchLine.count]).to eq([0, 0, 0])
    end

    it "excluir a linha e, depois, a área da disciplina" do
      delete research_line_path(@line)
      delete course_research_area_path(@course_area)
      expect(@course.reload.research_areas).to be_empty
    end

    it "mudar a linha para outra área que a disciplina tem" do
      FactoryBot.create(:course_research_area, course: @course, research_area: @other_area)
      put research_line_path(@line), params: { record: { name: @line.name, research_area: @other_area.id.to_s } }
      expect(@line.reload.research_area).to eq(@other_area)
    end
  end
end
