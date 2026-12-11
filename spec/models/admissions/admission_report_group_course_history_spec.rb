# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

RSpec.describe Admissions::AdmissionReportGroupCourseHistory, type: :model do
  let(:header_key) do
    "activerecord.attributes.admissions/admission_report_group.course_history_columns.courses"
  end

  def build_group(hide_empty_sections:)
    config = double(
      "admission_report_config", group_column_tabular: nil, hide_empty_sections:
    )
    described_class.new(config, nil, nil, [], nil)
  end

  it "has a translated header" do
    expect(I18n.exists?(header_key)).to be(true)
  end

  it "builds one section with a single column" do
    group = build_group(hide_empty_sections: false)
    group.prepare_config
    expect(group.sections.size).to eq(1)
    expect(group.sections[0][:columns].map { |c| c[:header] }).to eq([I18n.t(header_key)])
  end

  it "is hidden when there are no cells and empty sections are hidden" do
    group = build_group(hide_empty_sections: true)
    group.prepare_config
    expect(group.sections).to be_empty
  end
end
