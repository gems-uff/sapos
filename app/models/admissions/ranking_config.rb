# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class Admissions::RankingConfig < ActiveRecord::Base
  has_paper_trail

  POSITION = record_i18n_attr("position")
  MACHINE = record_i18n_attr("machine")

  IGNORE_CONDITION = record_i18n_attr("behavior_on_invalid_conditions.ignore")
  EXCEPTION_CONDITION = record_i18n_attr("behavior_on_invalid_conditions.exception")
  EXCEPTION_ON_MACHINE = record_i18n_attr("behavior_on_invalid_conditions.exception_on_machine")
  EXCEPTION_ON_PRECONDITION = record_i18n_attr("behavior_on_invalid_conditions.exception_on_precondition")
  BEHAVIOR_ON_INVALID_CONDITIONS = [
    IGNORE_CONDITION, EXCEPTION_CONDITION,
    EXCEPTION_ON_MACHINE,
    EXCEPTION_ON_PRECONDITION
  ]

  IGNORE_RANKING = record_i18n_attr("behavior_on_invalid_rankings.ignore")
  EXCEPTION_RANKING = record_i18n_attr("behavior_on_invalid_rankings.exception")
  BEHAVIOR_ON_INVALID_RANKINGS = [
    IGNORE_RANKING, EXCEPTION_RANKING
  ]

  has_many :ranking_columns, dependent: :destroy,
    class_name: "Admissions::RankingColumn"
  has_many :ranking_groups, dependent: :destroy,
    class_name: "Admissions::RankingGroup"
  has_many :ranking_processes, dependent: :destroy,
    class_name: "Admissions::RankingProcess"
  has_many :admission_process_rankings, dependent: :restrict_with_exception,
    class_name: "Admissions::AdmissionProcessRanking"
  has_many :admission_ranking_results, dependent: :destroy,
    class_name: "Admissions::AdmissionRankingResult"

  belongs_to :form_template, optional: true,
    class_name: "Admissions::FormTemplate"
  belongs_to :position_field, optional: true,
    class_name: "Admissions::FormField", foreign_key: "position_field_id"
  belongs_to :machine_field, optional: true,
    class_name: "Admissions::FormField", foreign_key: "machine_field_id"
  belongs_to :form_condition, optional: true,
    class_name: "Admissions::FormCondition"

  validates :name, presence: true, uniqueness: true
  validates :ranking_columns, length: { minimum: 1 }
  validates :ranking_processes, length: { minimum: 1 }
  validates :behavior_on_invalid_condition, presence: true,
    inclusion: { in: BEHAVIOR_ON_INVALID_CONDITIONS }
  validates :behavior_on_invalid_ranking, presence: true,
    inclusion: { in: BEHAVIOR_ON_INVALID_RANKINGS }
  validate :that_process_groups_exist
  validate :that_old_name_is_not_cited,
    on: :update, if: :will_save_change_to_name?

  # The ranking matches a process to its group by the exact name: a process
  # with an unknown group would have no limit of group
  def that_process_groups_exist
    names = nil
    self.ranking_processes.reject(&:marked_for_destruction?).each do |process|
      next if process.group.blank?
      # Loaded only when needed: once loaded, the association stays cached
      names ||= self.ranking_groups.reject(&:marked_for_destruction?).map(&:name)
      next if names.include?(process.group)
      errors.add(:ranking_processes, :group_not_found, group: process.group)
    end
  end


  accepts_nested_attributes_for :form_template, allow_destroy: false
  accepts_nested_attributes_for :position_field, allow_destroy: false
  accepts_nested_attributes_for :machine_field, allow_destroy: false

  before_validation :create_form_template

  def create_form_template
    if self.form_template.blank?
      self.form_template = Admissions::FormTemplate.new(
        name: self.name,
        template_type: Admissions::FormTemplate::RANKING
      )
      self.position_field = self.form_template.fields.build(
        field_type: Admissions::FormField::NUMBER
      )
      self.machine_field = self.form_template.fields.build(
        field_type: Admissions::FormField::STRING
      )
    end
    self.form_template.name = self.name
    self.position_field.name = "#{POSITION}/#{self.name}"
    self.machine_field.name = "#{MACHINE}/#{self.name}"
  end

  def to_label
    "#{self.name}"
  end

  def initialize_dup(other)
    super
    self.ranking_columns = other.ranking_columns.map(&:dup)
    self.ranking_groups = other.ranking_groups.map(&:dup)
    self.ranking_processes = other.ranking_processes.map(&:dup)
    self.form_condition = other.form_condition.dup
    self.form_template = nil
    self.create_form_template
  end

  private
    # "Posição/<nome>" and "Seletor/<nome>" are cited by name: renaming would leave those references pointing to a field that does not exist.
    def that_old_name_is_not_cited
      old_names = [POSITION, MACHINE].map { |p| "#{p}/#{name_in_database}" }
      # Another field with the same name keeps the references valid.
      old_names -= Admissions::FormField.where(name: old_names)
        .where.not(id: [position_field_id, machine_field_id].compact)
        .pluck(:name)
      return if old_names.empty?

      sources = sources_citing(old_names)
      return if sources.empty?

      labels = sources.map do |source|
        I18n.t("activerecord.errors.models.admissions/ranking_config.sources.#{source}")
      end
      errors.add(:name, :name_cited, sources: labels.join(", "))
    end

    def sources_citing(names)
      conditions = Admissions::FormCondition
        .where(mode: Admissions::FormCondition::CONDITION)
      {
        condition: cited?(conditions, :field, names),
        ranking_column: cited?(Admissions::RankingColumn, :name, names),
        report_column: cited?(Admissions::AdmissionReportColumn, :name, names),
        enrollment_number: cited?(
          Admissions::AdmissionProcess, :enrollment_number_field, names
        ),
        form_field: cited_in_form_fields?(names)
      }.select { |_source, cited| cited }.keys
    end

    def cited?(scope, column, names)
      (scope.where(column => names).pluck(column) & names).any?
    end

    # Formulas, emails and their conditions are free text inside the JSON
    def cited_in_form_fields?(names)
      # "Posição/Seleção 2" must not count as a citation of "Posição/Seleção"
      longer_names = Admissions::FormField.distinct.pluck(:name)
        .select { |other| names.any? { |n| other != n && other.start_with?(n) } }
        .sort_by { |other| -other.length }

      Admissions::FormField.where(field_type: [
        Admissions::FormField::CODE, Admissions::FormField::EMAIL
      ]).find_each.any? do |field|
        strings_in(parsed_configuration(field)).any? do |text|
          text = longer_names.reduce(text) { |t, other| t.gsub(other, "") }
          names.any? { |n| text.include?(n) }
        end
      end
    end

    def parsed_configuration(field)
      field.config_hash
    rescue JSON::ParserError, TypeError
      {}
    end

    def strings_in(value)
      case value
      when Hash then value.values.flat_map { |v| strings_in(v) }
      when Array then value.flat_map { |v| strings_in(v) }
      when String then [value]
      else []
      end
    end
end
