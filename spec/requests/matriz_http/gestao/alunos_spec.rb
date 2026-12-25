# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Grupos de perfis e menus em spec/support/http_matrix.rb (GRUPOS e MENUS).
# Um controller por linha: cada inclusão é um exemplo (ver GRUPOS), e
# spec/requests/matriz_http/menus_spec.rb cobra que nenhum controller falte.
RSpec.describe "Matriz HTTP: gestão, menu Alunos", type: :request do
  it_behaves_like "matriz HTTP", "gestao", "alunos", "students"
  it_behaves_like "matriz HTTP", "gestao", "alunos", "dismissals"
  it_behaves_like "matriz HTTP", "gestao", "alunos", "enrollments"
  it_behaves_like "matriz HTTP", "gestao", "alunos", "enrollment_holds"
  it_behaves_like "matriz HTTP", "gestao", "alunos", "levels"
  it_behaves_like "matriz HTTP", "gestao", "alunos", "dismissal_reasons"
  it_behaves_like "matriz HTTP", "gestao", "alunos", "enrollment_statuses"
  it_behaves_like "matriz HTTP", "gestao", "alunos", "student_majors"
end
