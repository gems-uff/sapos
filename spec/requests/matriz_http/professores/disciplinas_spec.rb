# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Grupos de perfis e menus em spec/support/http_matrix.rb (GRUPOS e MENUS).
# Um controller por linha: cada inclusão é um exemplo (ver GRUPOS), e
# spec/requests/matriz_http/menus_spec.rb cobra que nenhum controller falte.
RSpec.describe "Matriz HTTP: professores, menu Disciplinas", type: :request do
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "research_areas"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "research_lines"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "courses"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "course_types"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "course_classes"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "class_schedules"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "class_enrollments"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "allocations"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "enrollment_requests"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "class_enrollment_requests"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "course_research_areas"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "course_research_lines"
  it_behaves_like "matriz HTTP", "professores", "disciplinas", "enrollment_request_comments"
end
