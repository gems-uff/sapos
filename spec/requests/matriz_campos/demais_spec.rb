# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Matriz de campos (spec/support/field_matrix.rb), os demais perfis: o papel
# desconhecido, o usuário de dois papéis atuando em cada um, e o aluno.
# Um scaffold por linha: cada inclusão é um exemplo (ver GRUPOS), e
# spec/requests/matriz_campos/scaffolds_spec.rb cobra que nenhum falte.
RSpec.describe "Matriz de campos: demais perfis", type: :request do
  it_behaves_like "matriz de campos", "demais", "admissions/admission_applications"
  it_behaves_like "matriz de campos", "demais", "admissions/admission_pendencies"
  it_behaves_like "matriz de campos", "demais", "admissions/admission_phase_evaluations"
  it_behaves_like "matriz de campos", "demais", "admissions/admission_phase_results"
  it_behaves_like "matriz de campos", "demais", "admissions/admission_phases"
  it_behaves_like "matriz de campos", "demais", "admissions/admission_processes"
  it_behaves_like "matriz de campos", "demais", "admissions/admission_ranking_results"
  it_behaves_like "matriz de campos", "demais", "admissions/consolidation_form_fields"
  it_behaves_like "matriz de campos", "demais", "admissions/consolidation_templates"
  it_behaves_like "matriz de campos", "demais", "admissions/filled_form_fields"
  it_behaves_like "matriz de campos", "demais", "admissions/filled_forms"
  it_behaves_like "matriz de campos", "demais", "admissions/form_fields"
  it_behaves_like "matriz de campos", "demais", "admissions/form_templates"
  it_behaves_like "matriz de campos", "demais", "admissions/letter_requests"
  it_behaves_like "matriz de campos", "demais", "admissions/ranking_columns"
  it_behaves_like "matriz de campos", "demais", "admissions/ranking_configs"
  it_behaves_like "matriz de campos", "demais", "admissions/ranking_machines"
  it_behaves_like "matriz de campos", "demais", "admissions/ranking_processes"
  it_behaves_like "matriz de campos", "demais", "advisement_authorizations"
  it_behaves_like "matriz de campos", "demais", "advisements"
  it_behaves_like "matriz de campos", "demais", "class_enrollment_requests"
  it_behaves_like "matriz de campos", "demais", "class_enrollments"
  it_behaves_like "matriz de campos", "demais", "course_classes"
  it_behaves_like "matriz de campos", "demais", "course_types"
  it_behaves_like "matriz de campos", "demais", "courses"
  it_behaves_like "matriz de campos", "demais", "custom_variables"
  it_behaves_like "matriz de campos", "demais", "dismissal_reasons"
  it_behaves_like "matriz de campos", "demais", "dismissals"
  it_behaves_like "matriz de campos", "demais", "enrollment_requests"
  it_behaves_like "matriz de campos", "demais", "enrollment_statuses"
  it_behaves_like "matriz de campos", "demais", "enrollments"
  it_behaves_like "matriz de campos", "demais", "grants"
  it_behaves_like "matriz de campos", "demais", "levels"
  it_behaves_like "matriz de campos", "demais", "paper_professors"
  it_behaves_like "matriz de campos", "demais", "paper_students"
  it_behaves_like "matriz de campos", "demais", "papers"
  it_behaves_like "matriz de campos", "demais", "professors"
  it_behaves_like "matriz de campos", "demais", "roles"
  it_behaves_like "matriz de campos", "demais", "scholarship_durations"
  it_behaves_like "matriz de campos", "demais", "scholarship_suspensions"
  it_behaves_like "matriz de campos", "demais", "scholarship_types"
  it_behaves_like "matriz de campos", "demais", "scholarships"
  it_behaves_like "matriz de campos", "demais", "sponsors"
  it_behaves_like "matriz de campos", "demais", "students"
  it_behaves_like "matriz de campos", "demais", "user_roles"
  it_behaves_like "matriz de campos", "demais", "users"
  it_behaves_like "matriz de campos", "demais", "versions"
end
