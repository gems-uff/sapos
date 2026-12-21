# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class Admissions::AdmissionProcessDrop < ActiveRecordAttributesDrop
  define_drop_accessor :title
  define_drop_accessor :end_date
end
