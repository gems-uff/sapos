# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O "Remover" do subformulário tira a linha do envio, e o active_scaffold grava
# na associação só o que chegou. O destino da linha que não veio é o que a
# associação diz (dependent, before_remove): sem um dos dois que a apague, a
# chave do pai fica nula, e a linha sem pai segue no banco sem tela que a
# mostre. Aqui a linha removida de cada subformulário é apagada, com a versão
# de remoção no paper_trail. A fase em que há candidatura é recusada, em
# spec/requests/admissions/admission_process_phase_removal_spec.rb.
RSpec.describe "Linha removida do subformulário", type: :request do
  include AdmissionsScenarioHelpers

  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.remove@ic.uff.br", "Adm")
  end

  # Scaffold, associação do subformulário, factory do pai e factory da linha.
  subforms = [
    ["admissions/admission_committees", :members, :admission_committee, :admission_committee_member],
    ["admissions/admission_phases", :admission_phase_committees, :admission_phase, :admission_phase_committee],
    ["admissions/admission_processes", :phases, :admission_process, :admission_process_phase],
    ["admissions/admission_processes", :rankings, :admission_process, :admission_process_ranking],
    ["admissions/admission_report_configs", :groups, :admission_report_config, :admission_report_group],
    ["admissions/admission_report_configs", :ranking_columns, :admission_report_config, :ranking_column],
    ["admissions/admission_report_groups", :columns, :admission_report_group, :admission_report_column],
    ["admissions/consolidation_templates", :fields, :form_template, :form_field],
    ["admissions/form_conditions", :form_conditions, :form_condition, :form_condition],
    ["admissions/form_templates", :fields, :form_template, :form_field],
    ["admissions/ranking_configs", :ranking_columns, :ranking_config, :ranking_column],
    ["admissions/ranking_configs", :ranking_groups, :ranking_config, :ranking_group],
    ["admissions/ranking_configs", :ranking_processes, :ranking_config, :ranking_process],
    ["course_classes", :allocations, :course_class, :allocation],
    ["course_classes", :class_enrollments, :course_class, :class_enrollment],
    ["courses", :course_research_areas, :course, :course_research_area],
    ["courses", :course_research_lines, :course, :course_research_line],
    ["enrollment_requests", :class_enrollment_requests, :enrollment_request, :class_enrollment_request],
    ["enrollment_requests", :enrollment_request_comments, :enrollment_request, :enrollment_request_comment],
    ["enrollments", :accomplishments, :enrollment, :accomplishment],
    ["enrollments", :advisements, :enrollment, :advisement],
    ["enrollments", :class_enrollments, :enrollment, :class_enrollment],
    ["enrollments", :deferrals, :enrollment, :deferral],
    ["enrollments", :enrollment_holds, :enrollment, :enrollment_hold],
    ["enrollments", :scholarship_durations, :enrollment, :scholarship_duration],
    ["enrollments", :thesis_defense_committee_participations, :enrollment, :thesis_defense_committee_participation],
    ["levels", :advisement_authorizations, :level, :advisement_authorization],
    ["majors", :student_majors, :major, :student_major],
    ["papers", :paper_professors, :paper, :paper_professor],
    ["papers", :paper_students, :paper, :paper_student],
    ["phases", :phase_durations, :phase, :phase_duration],
    ["professors", :advisement_authorizations, :professor, :advisement_authorization],
    ["professors", :affiliations, :professor, :affiliation],
    ["professors", :professor_research_areas, :professor, :professor_research_area],
    ["professors", :professor_research_lines, :professor, :professor_research_line],
    ["queries", :params, :query, :query_param],
    ["research_areas", :professor_research_areas, :research_area, :professor_research_area],
    ["research_lines", :professor_research_lines, :research_line, :professor_research_line],
    ["scholarship_durations", :scholarship_suspensions, :scholarship_duration, :scholarship_suspension],
    ["scholarships", :scholarship_durations, :scholarship, :scholarship_duration],
    ["students", :student_majors, :student, :student_major],
  ]

  def parent_attributes(scaffold)
    case scaffold
    when "admissions/consolidation_templates"
      { template_type: Admissions::FormTemplate::CONSOLIDATION_FORM }
    when "scholarship_durations"
      level = FactoryBot.create(:level)
      { enrollment: FactoryBot.create(:enrollment, level: level),
        scholarship: FactoryBot.create(:scholarship, level: level) }
    else
      {}
    end
  end

  # O que a factory da linha não resolve sozinha com aquele pai.
  def row_attributes(scaffold, association, parent)
    case association
    when :fields
      return {} unless scaffold.end_with?("consolidation_templates")

      code_field("1").then { |field| field.merge(configuration: JSON.dump(field[:configuration])) }
    when :class_enrollment_requests
      { course_class: FactoryBot.create(:course_class) }
    when :accomplishments
      { phase: phase_of_level(parent.level) }
    when :deferrals
      { deferral_type: FactoryBot.create(:deferral_type, phase: phase_of_level(parent.level)) }
    when :advisements
      professor = FactoryBot.create(:professor)
      FactoryBot.create(:advisement_authorization, professor: professor, level: parent.level)
      { professor: professor }
    when :scholarship_durations
      other = scaffold == "enrollments" ? :scholarship : :enrollment
      { other => FactoryBot.create(other, level: parent.level) }
    when :course_research_lines
      { research_line: line_in_area_of(:course, parent) }
    when :professor_research_lines
      return { research_line: line_in_area_of(:professor, parent) } if scaffold == "professors"

      { professor: FactoryBot.create(:professor_research_area, research_area: parent.research_area).professor }
    else
      {}
    end
  end

  def phase_of_level(level)
    FactoryBot.create(:phase_duration, level: level).phase
  end

  def line_in_area_of(owner, record)
    area = FactoryBot.create(:"#{owner}_research_area", owner => record).research_area
    record.reload
    FactoryBot.create(:research_line, research_area: area)
  end

  # O envio traz a associação inteira, e a chave "0" é o campo oculto que o
  # formulário manda para a associação poder ficar vazia.
  def save_with(path, association, rows)
    put path, params: { record: { association => { "0" => "" }.merge(rows.to_h { |r| [r.id.to_s, { id: r.id.to_s }] }) } }
    expect(response).to redirect_to(%r{/#{path.split("/").second}})
  end

  subforms.each do |scaffold, association, factory, row_factory|
    it "é apagada: #{association} em #{scaffold}" do
      parent = FactoryBot.create(factory, **parent_attributes(scaffold))
      reflection = parent.class.reflect_on_association(association)
      reverse = "#{scaffold}_controller".camelize.constantize.active_scaffold_config.columns[association].association.reverse
      row = FactoryBot.create(row_factory, reverse => parent, **row_attributes(scaffold, association, parent))
      rows = reflection.klass.where(reflection.foreign_key => parent.id).to_a
      path = "/#{scaffold.delete_prefix("admissions/")}/#{parent.id}"

      save_with(path, association, rows)
      expect(reflection.klass.find_by(id: row.id)).to have_attributes(reflection.foreign_key => parent.id)

      save_with(path, association, rows - [row])
      expect(reflection.klass.find_by(id: row.id)).to be_nil
      expect(PaperTrail::Version.where(item_type: reflection.klass.name, item_id: row.id, event: "destroy").count).to eq(1)
    end
  end

  # Quem acrescentar um subformulário entra na lista acima.
  it "a lista cobre todo subformulário de coleção" do
    Rails.application.eager_load!
    configs = ApplicationController.descendants
      .select { |klass| klass.include?(ActiveScaffold::Actions::Core) && klass.active_scaffold_config }
      .index_with(&:active_scaffold_config)
    found = configs.flat_map do |klass, config|
      columns = []
      %i[create update].select { |action| config.actions.include?(action) }.each do |action|
        config.public_send(action).columns.each_column(flatten: true, skip_authorization: true) { |c| columns << c }
      end
      # Com form_ui a coluna é um campo, e não linhas; a oculta é a condição de
      # formulário, que o JavaScript monta em linhas.
      columns.filter_map do |c|
        [klass.controller_path, c.name] if c.association&.collection? && [nil, :hidden].include?(c.form_ui)
      end
    end

    expect(found.uniq).to match_array(subforms.map { |scaffold, association| [scaffold, association] })
  end
end
