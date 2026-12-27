# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Matriz de campos (spec/support/field_matrix.rb), os papéis de gestão.
# Um scaffold por linha: cada inclusão é um exemplo (ver GRUPOS), e
# spec/requests/matriz_campos/scaffolds_spec.rb cobra que nenhum falte.
RSpec.describe "Matriz de campos: gestão", type: :request do
  it_behaves_like "matriz de campos", "gestao", "admissions/admission_applications"
  it_behaves_like "matriz de campos", "gestao", "admissions/admission_pendencies"
  it_behaves_like "matriz de campos", "gestao", "admissions/admission_phase_evaluations"
  it_behaves_like "matriz de campos", "gestao", "admissions/admission_phase_results"
  it_behaves_like "matriz de campos", "gestao", "admissions/admission_phases"
  it_behaves_like "matriz de campos", "gestao", "admissions/admission_processes"
  it_behaves_like "matriz de campos", "gestao", "admissions/admission_ranking_results"
  it_behaves_like "matriz de campos", "gestao", "admissions/consolidation_form_fields"
  it_behaves_like "matriz de campos", "gestao", "admissions/consolidation_templates"
  it_behaves_like "matriz de campos", "gestao", "admissions/filled_form_fields"
  it_behaves_like "matriz de campos", "gestao", "admissions/filled_forms"
  it_behaves_like "matriz de campos", "gestao", "admissions/form_fields"
  it_behaves_like "matriz de campos", "gestao", "admissions/form_templates"
  it_behaves_like "matriz de campos", "gestao", "admissions/letter_requests"
  it_behaves_like "matriz de campos", "gestao", "admissions/ranking_columns"
  it_behaves_like "matriz de campos", "gestao", "admissions/ranking_configs"
  it_behaves_like "matriz de campos", "gestao", "admissions/ranking_machines"
  it_behaves_like "matriz de campos", "gestao", "admissions/ranking_processes"
  it_behaves_like "matriz de campos", "gestao", "advisement_authorizations"
  it_behaves_like "matriz de campos", "gestao", "advisements"
  it_behaves_like "matriz de campos", "gestao", "class_enrollment_requests"
  it_behaves_like "matriz de campos", "gestao", "class_enrollments"
  it_behaves_like "matriz de campos", "gestao", "course_classes"
  it_behaves_like "matriz de campos", "gestao", "course_types"
  it_behaves_like "matriz de campos", "gestao", "courses"
  it_behaves_like "matriz de campos", "gestao", "custom_variables"
  it_behaves_like "matriz de campos", "gestao", "dismissal_reasons"
  it_behaves_like "matriz de campos", "gestao", "dismissals"
  it_behaves_like "matriz de campos", "gestao", "enrollment_requests"
  it_behaves_like "matriz de campos", "gestao", "enrollment_statuses"
  it_behaves_like "matriz de campos", "gestao", "enrollments"
  it_behaves_like "matriz de campos", "gestao", "grants"
  it_behaves_like "matriz de campos", "gestao", "levels"
  it_behaves_like "matriz de campos", "gestao", "paper_professors"
  it_behaves_like "matriz de campos", "gestao", "paper_students"
  it_behaves_like "matriz de campos", "gestao", "papers"
  it_behaves_like "matriz de campos", "gestao", "professors"
  it_behaves_like "matriz de campos", "gestao", "roles"
  it_behaves_like "matriz de campos", "gestao", "scholarship_durations"
  it_behaves_like "matriz de campos", "gestao", "scholarship_suspensions"
  it_behaves_like "matriz de campos", "gestao", "scholarship_types"
  it_behaves_like "matriz de campos", "gestao", "scholarships"
  it_behaves_like "matriz de campos", "gestao", "sponsors"
  it_behaves_like "matriz de campos", "gestao", "students"
  it_behaves_like "matriz de campos", "gestao", "user_roles"
  it_behaves_like "matriz de campos", "gestao", "users"
  it_behaves_like "matriz de campos", "gestao", "versions"
end
