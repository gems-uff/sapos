# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A linha de pesquisa do professor tem de ser de uma área dele
# (ProfessorResearchLine#verify_area), e o formulário do professor cobra isso ao
# tirar a área. As outras telas que mexem na área têm de recusar também: o
# professor que ficasse com a linha sem a área não poderia mais ser gravado no
# formulário dele, nem para mudar o nome.
RSpec.describe "Área de pesquisa do professor com linha ligada a ela", type: :request do
  let(:refusal) { "Não é possível tirar a área de pesquisa Banco de Dados de Professor" }

  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_secretaria)], "sec.area@ic.uff.br", "Sec")
    @professor = FactoryBot.create(:professor, name: "Professor")
    @area = FactoryBot.create(:research_area, name: "Banco de Dados")
    @other_area = FactoryBot.create(:research_area)
    @professor_area = FactoryBot.create(:professor_research_area, professor: @professor, research_area: @area)
  end

  def link_line
    @line = FactoryBot.create(:research_line, name: "Dados Abertos", research_area: @area)
    @professor_line = FactoryBot.create(
      :professor_research_line, professor: Professor.find(@professor.id), research_line: @line
    )
  end

  def lines_without_area
    professor = Professor.find(@professor.id)
    professor.research_lines.reject { |line| professor.research_areas.include?(line.research_area) }
  end

  # O que o formulário do professor envia: as linhas dos dois subformulários.
  def save_professor(name, areas:, lines: {
    @professor_line.id.to_s => { id: @professor_line.id.to_s, research_line: @line.id.to_s },
  })
    put professor_path(@professor), params: { record: {
      name: name, professor_research_areas: areas, professor_research_lines: lines,
    } }
  end

  # O que o formulário da área envia.
  def save_area(professors:)
    put research_area_path(@area), params: { record: {
      name: "Nome Novo", code: @area.code, professor_research_areas: professors,
    } }
  end

  # O que o formulário da linha envia.
  def save_line(professors:)
    put research_line_path(@line), params: { record: {
      name: @line.name, research_area: @other_area.id.to_s, professor_research_lines: professors,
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

    it "ao apagar a área do professor" do
      delete professor_research_area_path(@professor_area), xhr: true
      expect(lines_without_area).to be_empty
      expect(@professor.reload.research_areas).to eq([@area])
      expect(response.body).to include(refusal, "Dados Abertos")
    end

    it "ao trocar a área do professor por outra" do
      put professor_research_area_path(@professor_area), params: { record: {
        professor: @professor.id.to_s, research_area: @other_area.id.to_s,
      } }
      expect(lines_without_area).to be_empty
      expect(@professor.reload.research_areas).to eq([@area])
      expect(response.body).to include(refusal, "Dados Abertos")
    end

    it "ao passar a área para outro professor" do
      put professor_research_area_path(@professor_area), params: { record: {
        professor: FactoryBot.create(:professor).id.to_s, research_area: @area.id.to_s,
      } }
      expect(lines_without_area).to be_empty
      expect(@professor.reload.research_areas).to eq([@area])
      expect(response.body).to include(refusal)
    end

    it "ao trocar a área no formulário do professor" do
      save_professor("Nome Novo", areas: {
        @professor_area.id.to_s => { id: @professor_area.id.to_s, research_area: @other_area.id.to_s },
      })
      expect(lines_without_area).to be_empty
      expect(@professor.reload.name).to eq("Professor")
    end

    it "ao tirar só a área, num envio do formulário do professor sem as linhas" do
      put professor_path(@professor), params: { record: { name: "Nome Novo", professor_research_areas: { "0" => "" } } }
      expect(lines_without_area).to be_empty
      expect(@professor.reload.name).to eq("Professor")
      expect(response.body).to include(refusal)
    end

    it "ao tirar o professor pelo formulário da área" do
      save_area(professors: { "0" => "" })
      expect(lines_without_area).to be_empty
      expect(@area.reload.name).to eq("Banco de Dados")
      expect(@professor.reload.research_areas).to eq([@area])
      expect(response.body).to include(refusal, "Dados Abertos")
    end

    it "ao trocar o professor no formulário da área" do
      save_area(professors: {
        @professor_area.id.to_s => {
          id: @professor_area.id.to_s, professor: FactoryBot.create(:professor).id.to_s
        },
      })
      expect(lines_without_area).to be_empty
      expect(@area.reload.name).to eq("Banco de Dados")
    end

    it "ao mudar a área da linha" do
      put research_line_path(@line), params: { record: {
        name: @line.name, research_area: @other_area.id.to_s,
      } }
      expect(lines_without_area).to be_empty
      expect(@line.reload.research_area).to eq(@area)
      expect(response.body).to include("não pode mudar", "Professor")
    end
  end

  describe "continua aceitando" do
    before(:each) { link_line }

    it "tirar a área e a linha no mesmo envio do professor" do
      save_professor("Nome Novo", areas: { "0" => "" }, lines: { "0" => "" })
      expect(@professor.reload.name).to eq("Nome Novo")
      expect([@professor.research_areas, @professor.research_lines]).to all(be_empty)
    end

    it "tirar a área e trocar a linha pela de outra área dele no mesmo envio" do
      other = FactoryBot.create(:professor_research_area, professor: @professor, research_area: @other_area)
      other_line = FactoryBot.create(:research_line, research_area: @other_area)
      save_professor("Nome Novo",
        areas: { other.id.to_s => { id: other.id.to_s, research_area: @other_area.id.to_s } },
        lines: { @professor_line.id.to_s => { id: @professor_line.id.to_s, research_line: other_line.id.to_s } })
      expect(@professor.reload.name).to eq("Nome Novo")
      expect(@professor.research_lines).to eq([other_line])
    end

    it "excluir o professor" do
      delete professor_path(@professor)
      expect(Professor.exists?(@professor.id)).to be(false)
      expect([ProfessorResearchArea.count, ProfessorResearchLine.count]).to eq([0, 0])
    end

    it "excluir a área, com a linha dela" do
      delete research_area_path(@area)
      expect(ResearchArea.exists?(@area.id)).to be(false)
      expect([ResearchLine.count, ProfessorResearchArea.count, ProfessorResearchLine.count]).to eq([0, 0, 0])
    end

    it "gravar a área com o professor nela" do
      save_area(professors: {
        @professor_area.id.to_s => { id: @professor_area.id.to_s, professor: @professor.id.to_s },
      })
      expect(@area.reload.name).to eq("Nome Novo")
    end

    it "tirar o professor e pôr de novo no mesmo envio da área" do
      save_area(professors: { "1000" => { professor: @professor.id.to_s } })
      expect(@area.reload.name).to eq("Nome Novo")
      expect(@professor.reload.research_areas).to eq([@area])
    end

    it "mudar a área da linha e tirar o professor dela no mesmo envio" do
      save_line(professors: { "0" => "" })
      expect(@line.reload.research_area).to eq(@other_area)
      expect(@professor.reload.research_lines).to be_empty
    end

    it "mudar a linha para outra área que o professor tem" do
      FactoryBot.create(:professor_research_area, professor: @professor, research_area: @other_area)
      save_line(professors: {
        @professor_line.id.to_s => { id: @professor_line.id.to_s, professor: @professor.id.to_s },
      })
      expect(@line.reload.research_area).to eq(@other_area)
    end

    it "tirar uma de duas ligações repetidas com a mesma área" do
      repeated = FactoryBot.build(:professor_research_area, professor: @professor, research_area: @area)
      repeated.save!(validate: false)
      delete professor_research_area_path(repeated)
      expect(ProfessorResearchArea.exists?(repeated.id)).to be(false)
    end
  end

  # O professor que ficou com a linha sem a área antes de as telas recusarem.
  describe "o professor que já está sem a área da linha volta a ser gravado" do
    before(:each) do
      link_line
      ProfessorResearchArea.where(id: @professor_area.id).delete_all
    end

    it "ao tirar a linha no formulário dele" do
      save_professor("Nome Novo", areas: { "0" => "" }, lines: { "0" => "" })
      expect(@professor.reload.name).to eq("Nome Novo")
    end

    it "depois de ligado de novo à área, pelo formulário da área" do
      save_area(professors: { "1000" => { professor: @professor.id.to_s } })
      save_professor("Nome Novo", areas: {
        ProfessorResearchArea.last.id.to_s => { id: ProfessorResearchArea.last.id.to_s, research_area: @area.id.to_s },
      })
      expect(@professor.reload.name).to eq("Nome Novo")
    end
  end
end
