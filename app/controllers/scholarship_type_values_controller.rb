# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class ScholarshipTypeValuesController < ApplicationController
  authorize_resource

  active_scaffold :scholarship_type_value do |config|
    columns = [:scholarship_type, :level, :value, :start_date, :end_date]

    config.list.columns = columns
    config.create.columns = columns
    config.update.columns = columns
    config.show.columns = columns

    config.columns[:level].form_ui = :select
    config.columns[:level].clear_link
    config.columns[:start_date].form_ui = :date_picker
    config.columns[:end_date].form_ui = :date_picker
    config.columns[:value].options[:format] = :currency

    config.subform.columns = [:level, :value, :start_date, :end_date]
  end
end
