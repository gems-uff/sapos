# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class CreateScholarshipTypeValues < ActiveRecord::Migration[8.1]
  def change
    create_table :scholarship_type_values do |t|
      t.belongs_to :scholarship_type, null: false, index: true
      t.belongs_to :level, null: false, index: true
      t.decimal :value, precision: 14, scale: 2, null: false
      t.date :start_date, null: false
      t.date :end_date

      t.timestamps
    end
  end
end
