# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# A busca por professor filtra as turmas, não os professores de cada turma.
# A coluna professors da lista tem includes, e o active_scaffold faz o eager
# load dela sob o WHERE da busca: a turma dividida aparece só com o professor
# que casou. O primeiro exemplo é o controle: sem busca, os dois aparecem.
require "rails_helper"

RSpec.describe "CourseClasses: busca por professor", type: :request do
  before(:each) do
    @admin = create_confirmed_user(
      [FactoryBot.create(:role_administrador)], "admin@ic.uff.br", "Admin",
      actual_role: Role::ROLE_ADMINISTRADOR
    )
    sign_in @admin
    @ana = FactoryBot.create(:professor, name: "Ana Silva")
    @bruno = FactoryBot.create(:professor, name: "Bruno Costa")
    @turma = FactoryBot.create(
      :course_class, name: "Turma dividida", professors: [@ana, @bruno],
      year: 2026, semester: 2
    )
  end

  def professores_na_linha
    doc = Nokogiri::HTML(response.body)
    linha = doc.css("tr[id$='-list-#{@turma.id}-row']").first
    expect(linha).to be_present, "a turma não está na lista"
    linha.css("td.professors-column").text.squish
  end

  it "controle: sem busca, a turma mostra os dois professores" do
    get course_classes_path
    expect(response).to have_http_status(:ok)
    expect(professores_na_linha).to include("Ana Silva").and include("Bruno Costa")
  end

  it "com busca por um professor, a turma continua mostrando os dois" do
    get course_classes_path, params: { search: { professors: "Ana" } }
    expect(response).to have_http_status(:ok)
    expect(professores_na_linha).to include("Ana Silva").and include("Bruno Costa")
  end
end
