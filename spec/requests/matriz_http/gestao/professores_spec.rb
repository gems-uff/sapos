# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Grupos de perfis e menus em spec/support/http_matrix.rb (GRUPOS e MENUS).
# Um controller por linha: cada inclusão é um exemplo (ver GRUPOS), e
# spec/requests/matriz_http/menus_spec.rb cobra que nenhum controller falte.
RSpec.describe "Matriz HTTP: gestão, menu Professores", type: :request do
  it_behaves_like "matriz HTTP", "gestao", "professores", "professors"
  it_behaves_like "matriz HTTP", "gestao", "professores", "advisements"
  it_behaves_like "matriz HTTP", "gestao", "professores", "advisement_authorizations"
  it_behaves_like "matriz HTTP", "gestao", "professores", "thesis_defense_committee_participations"
  it_behaves_like "matriz HTTP", "gestao", "professores", "grants"
  it_behaves_like "matriz HTTP", "gestao", "professores", "papers"
  it_behaves_like "matriz HTTP", "gestao", "professores", "affiliation"
  it_behaves_like "matriz HTTP", "gestao", "professores", "paper_professors"
  it_behaves_like "matriz HTTP", "gestao", "professores", "paper_students"
  it_behaves_like "matriz HTTP", "gestao", "professores", "professor_research_areas"
  it_behaves_like "matriz HTTP", "gestao", "professores", "professor_research_lines"
end
