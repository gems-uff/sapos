# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class ScholarshipTypeValue < ApplicationRecord
  include PeriodConcern

  has_paper_trail

  belongs_to :scholarship_type, optional: false
  belongs_to :level, optional: false

  validates :value, presence: true,
    numericality: { greater_than_or_equal_to: 0, allow_nil: true }
  validates :start_date, presence: true
  validates_date :end_date, allow_blank: true

  period scope: [:scholarship_type_id, :level_id],
    parents: { scholarship_type: :scholarship_type_values },
    end_inclusive: false

  scope :active, -> { where(end_date: nil) }
  scope :on_date, ->(date) {
    where(
      "scholarship_type_values.start_date <= ? AND " \
      "(scholarship_type_values.end_date > ? OR scholarship_type_values.end_date IS NULL)",
      date, date
    )
  }

  def to_label
    [level&.to_label, (I18n.l(start_date) if start_date)].compact.join(" ")
  end
end
