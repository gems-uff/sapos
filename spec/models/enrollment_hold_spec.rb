# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

RSpec.configure do |c|
  c.include DateHelpers
end

RSpec.describe EnrollmentHold, type: :model do
  it { should be_able_to_be_destroyed }

  before(:all) do
    @destroy_later = []
  end
  after(:each) do
    @destroy_later.each(&:delete)
    @destroy_later.clear
  end

  let(:enrollment) {
    FactoryBot.build(:enrollment, admission_date: YearSemester.current.semester_begin - 2.years)
  }
  let(:enrollment_hold) do
    EnrollmentHold.new(
      enrollment: enrollment,
      semester: YearSemester.current.semester,
      year: YearSemester.current.year,
      number_of_semesters: 1
    )
  end
  subject { enrollment_hold }
  describe "Validations" do
    it { should be_valid }
    it { should belong_to(:enrollment).required(true) }
    it { should validate_presence_of(:year) }
    it { should validate_inclusion_of(:semester).in_array([1, 2]) }
    it { should validate_presence_of(:semester) }
    it { should validate_numericality_of(:number_of_semesters).is_greater_than_or_equal_to(1) }
    it { should validate_presence_of(:number_of_semesters) }

    describe "base" do
      # O trancamento do primeiro semestre de 2026 termina em 31/07/2026, e o do
      # segundo de 2027, em 29/02/2028. O desligamento guarda mês e ano e vale
      # pelo mês inteiro.
      def hold_dismissed_on(date, semester:)
        enrollment = FactoryBot.create(:enrollment, admission_date: Date.new(2024, 3, 1))
        FactoryBot.create(:dismissal, enrollment: enrollment, date: date)
        EnrollmentHold.new(
          enrollment: enrollment.reload, year: semester == 1 ? 2026 : 2027, semester: semester, number_of_semesters: 1
        )
      end

      context "should be valid when" do
        it "ends in the dismissal month" do
          expect(hold_dismissed_on(Date.new(2026, 7, 1), semester: 1)).to be_valid
          expect(hold_dismissed_on(Date.new(2028, 2, 1), semester: 2)).to be_valid
        end

        it "ends before the dismissal month" do
          expect(hold_dismissed_on(Date.new(2026, 8, 1), semester: 1)).to be_valid
        end
      end
      context "should have error when" do
        it "year-semester is before enrollment admission date" do
          @destroy_later << e = FactoryBot.create(:enrollment)
          enrollment_hold.enrollment = e
          enrollment_hold.year = e.admission_date.year - 1
          enrollment_hold.semester = 1
          expect(enrollment_hold).to have_error(:before_admission_date).on :base
        end

        it "year-semester is before enrollment admission date" do
          @destroy_later << d = FactoryBot.create(:dismissal)
          e = d.enrollment
          enrollment_hold.enrollment = e
          enrollment_hold.year = e.admission_date.year
          enrollment_hold.semester = 1
          enrollment_hold.number_of_semesters = 20
          expect(enrollment_hold).to have_error(:after_dismissal_date).on :base
        end

        it "ends in the month after the dismissal month" do
          expect(hold_dismissed_on(Date.new(2026, 6, 1), semester: 1)).to have_error(:after_dismissal_date).on :base
          expect(hold_dismissed_on(Date.new(2028, 1, 1), semester: 2)).to have_error(:after_dismissal_date).on :base
        end

        it "exist class enrollment in enrollment hold period" do
          @destroy_later << e = FactoryBot.create(:enrollment)
          @destroy_later << cc = FactoryBot.create(:course_class, year: e.admission_date.year + 2)
          @destroy_later << FactoryBot.create(:class_enrollment, enrollment: e, course_class: cc)
          enrollment_hold.enrollment = e
          enrollment_hold.year = e.admission_date.year + 1
          enrollment_hold.semester = 2
          enrollment_hold.number_of_semesters = 6
          expect(enrollment_hold).to have_error(:class_enrollments_exist).on :base
        end
      end
    end
  end

  describe "Methods" do
    context "to_label" do
      it "should return the semester and the number of semesters" do
        enrollment_hold.year = 2014
        enrollment_hold.semester = 1
        enrollment_hold.number_of_semesters = 2

        expect(enrollment_hold.to_label).to eq("2014.1 - 2 semestres")
      end
    end

    it "should set class_enrollment_requests to INVALID when hold is created for the same semester" do
      @destroy_later << e = FactoryBot.create(:enrollment, admission_date: 2.years.ago.to_date)
      @destroy_later << cc = FactoryBot.create(:course_class, year: YearSemester.current.year, semester: YearSemester.current.semester)
      @destroy_later << er = FactoryBot.create(:enrollment_request, enrollment: e, year: YearSemester.current.year, semester: YearSemester.current.semester)
      @destroy_later << cer = FactoryBot.create(:class_enrollment_request, enrollment_request: er, course_class: cc, action: ClassEnrollmentRequest::INSERT)
      @destroy_later << FactoryBot.create(:enrollment_hold, enrollment: e,
        year: YearSemester.current.year, semester: YearSemester.current.semester)
      expect(cer.reload.status).to eq(ClassEnrollmentRequest::INVALID)
    end
  end
end
