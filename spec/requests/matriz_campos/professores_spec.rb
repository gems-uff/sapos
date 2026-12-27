# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Matriz de campos (spec/support/field_matrix.rb), o professor nas três
# configurações de lançamento de nota e sem professor vinculado.
# Um scaffold por linha: cada inclusão é um exemplo (ver GRUPOS), e
# spec/requests/matriz_campos/scaffolds_spec.rb cobra que nenhum falte.
RSpec.describe "Matriz de campos: professores", type: :request do
  it_behaves_like "matriz de campos", "professores", "admissions/admission_applications"
  it_behaves_like "matriz de campos", "professores", "admissions/admission_pendencies"
  it_behaves_like "matriz de campos", "professores", "admissions/admission_phase_evaluations"
  it_behaves_like "matriz de campos", "professores", "admissions/admission_phase_results"
  it_behaves_like "matriz de campos", "professores", "admissions/admission_phases"
  it_behaves_like "matriz de campos", "professores", "admissions/admission_processes"
  it_behaves_like "matriz de campos", "professores", "admissions/admission_ranking_results"
  it_behaves_like "matriz de campos", "professores", "admissions/consolidation_form_fields"
  it_behaves_like "matriz de campos", "professores", "admissions/consolidation_templates"
  it_behaves_like "matriz de campos", "professores", "admissions/filled_form_fields"
  it_behaves_like "matriz de campos", "professores", "admissions/filled_forms"
  it_behaves_like "matriz de campos", "professores", "admissions/form_fields"
  it_behaves_like "matriz de campos", "professores", "admissions/form_templates"
  it_behaves_like "matriz de campos", "professores", "admissions/letter_requests"
  it_behaves_like "matriz de campos", "professores", "admissions/ranking_columns"
  it_behaves_like "matriz de campos", "professores", "admissions/ranking_configs"
  it_behaves_like "matriz de campos", "professores", "admissions/ranking_machines"
  it_behaves_like "matriz de campos", "professores", "admissions/ranking_processes"
  it_behaves_like "matriz de campos", "professores", "advisement_authorizations"
  it_behaves_like "matriz de campos", "professores", "advisements"
  it_behaves_like "matriz de campos", "professores", "class_enrollment_requests"
  it_behaves_like "matriz de campos", "professores", "class_enrollments"
  it_behaves_like "matriz de campos", "professores", "course_classes"
  it_behaves_like "matriz de campos", "professores", "course_types"
  it_behaves_like "matriz de campos", "professores", "courses"
  it_behaves_like "matriz de campos", "professores", "custom_variables"
  it_behaves_like "matriz de campos", "professores", "dismissal_reasons"
  it_behaves_like "matriz de campos", "professores", "dismissals"
  it_behaves_like "matriz de campos", "professores", "enrollment_requests"
  it_behaves_like "matriz de campos", "professores", "enrollment_statuses"
  it_behaves_like "matriz de campos", "professores", "enrollments"
  it_behaves_like "matriz de campos", "professores", "grants"
  it_behaves_like "matriz de campos", "professores", "levels"
  it_behaves_like "matriz de campos", "professores", "paper_professors"
  it_behaves_like "matriz de campos", "professores", "paper_students"
  it_behaves_like "matriz de campos", "professores", "papers"
  it_behaves_like "matriz de campos", "professores", "professors"
  it_behaves_like "matriz de campos", "professores", "roles"
  it_behaves_like "matriz de campos", "professores", "scholarship_durations"
  it_behaves_like "matriz de campos", "professores", "scholarship_suspensions"
  it_behaves_like "matriz de campos", "professores", "scholarship_types"
  it_behaves_like "matriz de campos", "professores", "scholarships"
  it_behaves_like "matriz de campos", "professores", "sponsors"
  it_behaves_like "matriz de campos", "professores", "students"
  it_behaves_like "matriz de campos", "professores", "user_roles"
  it_behaves_like "matriz de campos", "professores", "users"
  it_behaves_like "matriz de campos", "professores", "versions"
end
