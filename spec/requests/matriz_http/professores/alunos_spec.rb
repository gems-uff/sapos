# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Grupos de perfis e menus em spec/support/http_matrix.rb (GRUPOS e MENUS).
# Um controller por linha: cada inclusão é um exemplo (ver GRUPOS), e
# spec/requests/matriz_http/menus_spec.rb cobra que nenhum controller falte.
RSpec.describe "Matriz HTTP: professores, menu Alunos", type: :request do
  it_behaves_like "matriz HTTP", "professores", "alunos", "students"
  it_behaves_like "matriz HTTP", "professores", "alunos", "dismissals"
  it_behaves_like "matriz HTTP", "professores", "alunos", "enrollments"
  it_behaves_like "matriz HTTP", "professores", "alunos", "enrollment_holds"
  it_behaves_like "matriz HTTP", "professores", "alunos", "levels"
  it_behaves_like "matriz HTTP", "professores", "alunos", "dismissal_reasons"
  it_behaves_like "matriz HTTP", "professores", "alunos", "enrollment_statuses"
  it_behaves_like "matriz HTTP", "professores", "alunos", "student_majors"
end
