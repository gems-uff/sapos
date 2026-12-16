# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Pedidos de inscrição: ordenação por professor", type: :request do
  before(:each) do
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_administrador)], "admin.professor.sort@example.com"
    )
    @level = FactoryBot.create(:level)
    @professor_a = FactoryBot.create(:professor, name: "Professor A")
    @professor_b = FactoryBot.create(:professor, name: "Professor B")
    @professor_c = FactoryBot.create(:professor, name: "Professor C")

    @multi_professor_class = FactoryBot.create(
      :course_class,
      year: 2020,
      semester: 1,
      professors: [@professor_a, @professor_b]
    )
    @single_professor_class = FactoryBot.create(
      :course_class,
      year: 2020,
      semester: 1,
      professors: [@professor_c]
    )
    @multi_professor_request = create_class_enrollment_request(
      @multi_professor_class, "M-PROF-1"
    )
    @single_professor_request = create_class_enrollment_request(
      @single_professor_class, "M-PROF-2"
    )
  end

  def create_class_enrollment_request(course_class, enrollment_number)
    enrollment = FactoryBot.create(
      :enrollment, level: @level, enrollment_number: enrollment_number
    )
    enrollment_request = FactoryBot.create(
      :enrollment_request,
      enrollment: enrollment,
      year: 2020,
      semester: 1
    )
    FactoryBot.create(
      :class_enrollment_request,
      enrollment_request: enrollment_request,
      course_class: course_class,
      status: ClassEnrollmentRequest::VALID
    )
  end

  def listed_request_ids
    Nokogiri::HTML(response.body).css("tr.record[data-refresh]")
      .map { |row| row["data-refresh"].to_i }
  end

  it "does not repeat a request across pages when its class has multiple professors" do
    sorting = { sort: "professor", sort_direction: "ASC", limit: 1 }
    get class_enrollment_requests_path, params: sorting.merge(page: 1)
    expect(response).to have_http_status(:ok)
    first_page = listed_request_ids

    get class_enrollment_requests_path, params: sorting.merge(page: 2)
    expect(response).to have_http_status(:ok)
    second_page = listed_request_ids

    expect(first_page).to contain_exactly(@multi_professor_request.id)
    expect(second_page).to contain_exactly(@single_professor_request.id)
  end
end
