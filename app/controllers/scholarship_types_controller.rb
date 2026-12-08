# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class ScholarshipTypesController < ApplicationController
  authorize_resource

  active_scaffold :scholarship_type do |config|
    config.list.sorting = { name: "ASC" }
    config.create.label = :create_scholarship_type_label
    config.columns = [:name, :scholarship_type_values]
    config.list.columns = [:name]
    config.create.columns = [:name, :scholarship_type_values]
    config.update.columns = [:name, :scholarship_type_values]
    config.show.columns = [:name, :scholarship_type_values]

    config.actions.exclude :deleted_records
  end
end
