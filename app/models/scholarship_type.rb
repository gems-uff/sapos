# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Represents a type of Scholarship
class ScholarshipType < ApplicationRecord
  has_paper_trail

  has_many :scholarships, dependent: :restrict_with_exception

  has_many :scholarship_type_values, dependent: :destroy
  accepts_nested_attributes_for :scholarship_type_values, allow_destroy: false, reject_if: :all_blank
  validates :name, presence: true, uniqueness: true

  def to_label
    "#{self.name}"
  end
end
