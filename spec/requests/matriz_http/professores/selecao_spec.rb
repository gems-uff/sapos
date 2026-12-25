# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Grupos de perfis e menus em spec/support/http_matrix.rb (GRUPOS e MENUS).
# Um controller por linha: cada inclusão é um exemplo (ver GRUPOS), e
# spec/requests/matriz_http/menus_spec.rb cobra que nenhum controller falte.
RSpec.describe "Matriz HTTP: professores, menu Seleção", type: :request do
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_processes"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/form_templates"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/consolidation_templates"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_committees"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_phases"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/ranking_configs"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/ranking_machines"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_applications"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_committee_members"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_pendencies"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_phase_committees"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_phase_evaluations"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_phase_results"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_process_phases"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_process_rankings"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_ranking_results"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_report_columns"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_report_configs"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/admission_report_groups"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/consolidation_form_fields"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/filled_form_field_scholarities"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/filled_form_fields"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/filled_forms"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/form_conditions"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/form_fields"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/letter_requests"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/ranking_columns"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/ranking_groups"
  it_behaves_like "matriz HTTP", "professores", "selecao", "admissions/ranking_processes"
end
