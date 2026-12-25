# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Grupos de perfis e menus em spec/support/http_matrix.rb (GRUPOS e MENUS).
# Um controller por linha: cada inclusão é um exemplo (ver GRUPOS), e
# spec/requests/matriz_http/menus_spec.rb cobra que nenhum controller falte.
RSpec.describe "Matriz HTTP: professores, menu Professores", type: :request do
  it_behaves_like "matriz HTTP", "professores", "professores", "professors"
  it_behaves_like "matriz HTTP", "professores", "professores", "advisements"
  it_behaves_like "matriz HTTP", "professores", "professores", "advisement_authorizations"
  it_behaves_like "matriz HTTP", "professores", "professores", "thesis_defense_committee_participations"
  it_behaves_like "matriz HTTP", "professores", "professores", "grants"
  it_behaves_like "matriz HTTP", "professores", "professores", "papers"
  it_behaves_like "matriz HTTP", "professores", "professores", "affiliation"
  it_behaves_like "matriz HTTP", "professores", "professores", "paper_professors"
  it_behaves_like "matriz HTTP", "professores", "professores", "paper_students"
  it_behaves_like "matriz HTTP", "professores", "professores", "professor_research_areas"
  it_behaves_like "matriz HTTP", "professores", "professores", "professor_research_lines"
end
