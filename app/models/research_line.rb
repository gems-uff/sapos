# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class ResearchLine < ApplicationRecord
  has_paper_trail

  belongs_to :research_area, optional: false

  has_many :course_research_lines, dependent: :destroy
  has_many :courses, through: :course_research_lines
  has_many :enrollments, dependent: :nullify
  has_many :professor_research_lines, dependent: :destroy
  has_many :professors, through: :professor_research_lines

  validates :name, presence: true, uniqueness: true
  validate :keep_area_of_owners, on: :update, if: :research_area_id_changed?

  private
    # O professor ou a disciplina com a linha tem de ter a área dela. Lê as
    # ligações da memória: o formulário tira o professor e muda a área no mesmo
    # envio.
    def keep_area_of_owners
      return if research_area.blank?

      owners = professor_research_lines.map(&:professor) + course_research_lines.map(&:course)
      owners = owners.compact.uniq.reject { |owner| owner.research_areas.include?(research_area) }
      return if owners.empty?

      errors.add(:research_area, :missing_in_owners, owners: owners.map(&:name_in_database).sort.to_sentence)
    end
end
