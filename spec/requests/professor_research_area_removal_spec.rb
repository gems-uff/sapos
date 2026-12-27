# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A linha de pesquisa do professor tem de ser de uma área dele
# (ProfessorResearchLine#verify_area), e o formulário do professor cobra isso ao
# tirar a área. As outras telas que mexem na área não conferem as linhas: o
# professor fica com a linha sem a área, e o formulário dele passa a recusar
# qualquer gravação. A regra vale nos dois consertos possíveis, recusar a
# mudança ou levar a linha junto.
RSpec.describe "Área de pesquisa do professor com linha ligada a ela", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_secretaria)], "sec.area@ic.uff.br", "Sec")
    @professor = FactoryBot.create(:professor, name: "Professor")
    @area = FactoryBot.create(:research_area)
    @other_area = FactoryBot.create(:research_area)
    @professor_area = FactoryBot.create(:professor_research_area, professor: @professor, research_area: @area)
  end

  def link_line
    @line = FactoryBot.create(:research_line, research_area: @area)
    @professor_line = FactoryBot.create(
      :professor_research_line, professor: Professor.find(@professor.id), research_line: @line
    )
  end

  def lines_without_area
    professor = Professor.find(@professor.id)
    professor.research_lines.reject { |line| professor.research_areas.include?(line.research_area) }
  end

  # O que o formulário do professor envia: as linhas dos dois subformulários.
  def save_professor(name, areas:)
    put professor_path(@professor), params: { record: {
      name: name, professor_research_areas: areas,
      professor_research_lines: {
        @professor_line.id.to_s => { id: @professor_line.id.to_s, research_line: @line.id.to_s },
      },
    } }
  end

  it "o professor com a área e a linha é gravado (controle)" do
    link_line
    save_professor("Nome Novo", areas: {
      @professor_area.id.to_s => { id: @professor_area.id.to_s, research_area: @area.id.to_s },
    })
    expect(@professor.reload.name).to eq("Nome Novo")
  end

  it "o formulário do professor recusa tirar a área da linha (controle)" do
    link_line
    save_professor("Nome Novo", areas: { "0" => "" })
    expect(@professor.reload.name).to eq("Professor")
    expect(@professor.research_areas).to eq([@area])
  end

  it "a área sem linha ligada sai do professor (controle)" do
    delete professor_research_area_path(@professor_area)
    expect(@professor.reload.research_areas).to be_empty
  end

  describe "não deixa o professor com a linha sem a área" do
    before(:each) { link_line }

    it "ao apagar a área do professor", pending: "issue #821" do
      delete professor_research_area_path(@professor_area)
      expect(lines_without_area).to be_empty
    end

    it "ao trocar a área do professor por outra", pending: "issue #821" do
      put professor_research_area_path(@professor_area), params: { record: {
        professor: @professor.id.to_s, research_area: @other_area.id.to_s,
      } }
      expect(lines_without_area).to be_empty
    end

    it "ao tirar o professor pelo formulário da área", pending: "issue #821" do
      put research_area_path(@area), params: { record: {
        name: @area.name, code: @area.code, professor_research_areas: { "0" => "" },
      } }
      expect(lines_without_area).to be_empty
    end

    it "ao mudar a área da linha", pending: "issue #821" do
      put research_line_path(@line), params: { record: {
        name: @line.name, research_area: @other_area.id.to_s,
      } }
      expect(lines_without_area).to be_empty
    end
  end
end
