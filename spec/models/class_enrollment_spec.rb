# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

RSpec.describe ClassEnrollment, type: :model do
  it { should be_able_to_be_destroyed }
  it { should have_one(:class_enrollment_request).dependent(:nullify) }

  before(:all) do
    @destroy_later = []
  end
  after(:each) do
    @destroy_later.each(&:delete)
    @destroy_later.clear
  end
  let(:course_class) { FactoryBot.build(:course_class) }
  let(:enrollment) { FactoryBot.build(:enrollment) }

  let(:class_enrollment) do
    ClassEnrollment.new(
      enrollment: enrollment,
      course_class: course_class,
      situation: ClassEnrollment::REGISTERED
    )
  end
  subject { class_enrollment }
  describe "Validations" do
    it { should be_valid }
    it { should belong_to(:course_class).required(true) }
    it { should belong_to(:enrollment).required(true) }
    it { should validate_uniqueness_of(:course_class).scoped_to(:enrollment_id) }
    it { should validate_inclusion_of(:situation).in_array([
      ClassEnrollment::REGISTERED,
      ClassEnrollment::APPROVED,
      ClassEnrollment::DISAPPROVED
    ]) }
    it { should validate_presence_of(:situation) }

    describe "grade for situation" do
      context "should be valid when" do
        it "situation is registered and grade is nil" do
          class_enrollment.situation = ClassEnrollment::REGISTERED
          class_enrollment.grade = nil
          allow(class_enrollment).to receive(:course_has_grade).and_return(true)
          expect(class_enrollment).to have(0).errors_on :grade
        end
        it "situation is aproved and grade is greater than 59" do
          class_enrollment.situation = ClassEnrollment::APPROVED
          class_enrollment.grade = 60
          allow(class_enrollment).to receive(:course_has_grade).and_return(true)
          expect(class_enrollment).to have(0).errors_on :grade
        end
        it "situation is disapproved and grade is less than 60" do
          class_enrollment.situation = ClassEnrollment::DISAPPROVED
          class_enrollment.grade = 59
          allow(class_enrollment).to receive(:course_has_grade).and_return(true)
          expect(class_enrollment).to have(0).errors_on :grade
        end
        it "course does not have grade and grade is null" do
          class_enrollment.situation = ClassEnrollment::APPROVED
          class_enrollment.grade = nil
          allow(class_enrollment).to receive(:course_has_grade).and_return(false)
          expect(class_enrollment).to have(0).errors_on :grade
        end
      end
      context "should have error grade_for_situation_registered when" do
        it "situation is registered and grade is not null" do
          class_enrollment.situation = ClassEnrollment::REGISTERED
          class_enrollment.grade = 100
          allow(class_enrollment).to receive(:course_has_grade).and_return(true)
          expect(class_enrollment).to have_error(:grade_for_situation_registered).on :grade
        end
      end
      context "should have error grade_for_situation_aproved when" do
        it "situation is aproved and grade is null" do
          class_enrollment.situation = ClassEnrollment::APPROVED
          class_enrollment.grade = nil
          allow(class_enrollment).to receive(:course_has_grade).and_return(true)
          expect(class_enrollment).to have_error(:grade_for_situation_aproved).with_parameters(
            minimum_grade_for_approval: (CustomVariable.minimum_grade_for_approval.to_f / 10.0).to_s.tr(".", ",")
          ).on :grade
        end
        it "situation is aproved and grade is less than 60" do
          class_enrollment.situation = ClassEnrollment::APPROVED
          class_enrollment.grade = 59
          allow(class_enrollment).to receive(:course_has_grade).and_return(true)
          expect(class_enrollment).to have_error(:grade_for_situation_aproved).with_parameters(
            minimum_grade_for_approval: (CustomVariable.minimum_grade_for_approval.to_f / 10.0).to_s.tr(".", ",")
          ).on :grade
        end
      end
      context "should have error grade_for_situation_disapproved when" do
        it "situation is disapproved and grade is null" do
          class_enrollment.situation = ClassEnrollment::DISAPPROVED
          class_enrollment.grade = nil
          allow(class_enrollment).to receive(:course_has_grade).and_return(true)
          expect(class_enrollment).to have_error(:grade_for_situation_disapproved).with_parameters(
            minimum_grade_for_approval: (CustomVariable.minimum_grade_for_approval.to_f / 10.0).to_s.tr(".", ",")
          ).on :grade
        end
        it "situation is disapproved and grade is greater than 59" do
          class_enrollment.situation = ClassEnrollment::DISAPPROVED
          class_enrollment.grade = 60
          allow(class_enrollment).to receive(:course_has_grade).and_return(true)
          expect(class_enrollment).to have_error(:grade_for_situation_disapproved).with_parameters(
            minimum_grade_for_approval: (CustomVariable.minimum_grade_for_approval.to_f / 10.0).to_s.tr(".", ",")
          ).on :grade
        end
      end
      context "should have error grade_filled_for_course_without_score when" do
        it "course does not have grade and grade is filled" do
          class_enrollment.situation = ClassEnrollment::DISAPPROVED
          class_enrollment.grade = 59
          allow(class_enrollment).to receive(:course_has_grade).and_return(false)
          expect(class_enrollment).to have_error(:grade_filled_for_course_without_score).on :grade
        end
      end

      context "should have error grade_gt_100 when" do
        it "grade if greater than 100" do
          class_enrollment.situation = ClassEnrollment::APPROVED
          class_enrollment.grade = 101
          allow(class_enrollment).to receive(:course_has_grade).and_return(true)
          expect(class_enrollment).to have_error(:grade_gt_100).on :grade
        end
      end

      context "should have error grade_lt_0 when" do
        it "grade if lower than 0" do
          class_enrollment.situation = ClassEnrollment::APPROVED
          class_enrollment.grade = -1
          allow(class_enrollment).to receive(:course_has_grade).and_return(true)
          expect(class_enrollment).to have_error(:grade_lt_0).on :grade
        end
      end
    end
    describe "disapproved_by_absence for situation" do
      context "should be valid when" do
        it "situation is registered and disapproved_by_absence is false" do
          class_enrollment.situation = ClassEnrollment::REGISTERED
          class_enrollment.disapproved_by_absence = false
          expect(class_enrollment).to have(0).errors_on :disapproved_by_absence
        end
        it "situation is aproved and disapproved_by_absence is false" do
          class_enrollment.situation = ClassEnrollment::APPROVED
          class_enrollment.disapproved_by_absence = false
          expect(class_enrollment).to have(0).errors_on :disapproved_by_absence
        end
        it "situation is disapproved and disapproved_by_absence is false" do
          class_enrollment.situation = ClassEnrollment::DISAPPROVED
          class_enrollment.disapproved_by_absence = false
          expect(class_enrollment).to have(0).errors_on :disapproved_by_absence
        end
        it "situation is disapproved and disapproved_by_absence is true" do
          class_enrollment.situation = ClassEnrollment::DISAPPROVED
          class_enrollment.disapproved_by_absence = true
          expect(class_enrollment).to have(0).errors_on :disapproved_by_absence
        end
      end
      context "should have error disapproved_by_absence_for_situation_registered when" do
        it "situation is registered and disapproved_by_absence is true" do
          class_enrollment.situation = ClassEnrollment::REGISTERED
          class_enrollment.disapproved_by_absence = true
          expect(class_enrollment).to have_error(:disapproved_by_absence_for_situation_registered).on :disapproved_by_absence
        end
      end
      context "should have error disapproved_by_absence_for_situation_aproved when" do
        it "situation is aproved and grade is null" do
          class_enrollment.situation = ClassEnrollment::APPROVED
          class_enrollment.disapproved_by_absence = true
          expect(class_enrollment).to have_error(:disapproved_by_absence_for_situation_aproved).on :disapproved_by_absence
        end
      end
      context "should have error enrollment_is_held when" do
        it "enrollment has an enrollment hold conflicting the date of course_class" do
          @destroy_later << e = FactoryBot.create(:enrollment, admission_date: 3.years.ago.at_beginning_of_month.to_date)
          @destroy_later << cc = FactoryBot.create(:course_class, year: 1.year.ago.year, semester: 1)
          @destroy_later << FactoryBot.create(:enrollment_hold, enrollment: e,
           year: 2.years.ago.year, number_of_semesters: 4)
          class_enrollment.enrollment = e
          class_enrollment.course_class = cc
          expect(class_enrollment).to have_error(:enrollment_is_held).on :enrollment
        end
      end
    end
  end
  describe "Methods" do
    describe "grade=" do
      context "parameter is a String number" do
        it "converts comma separated numbers" do
          class_enrollment.grade = "4,5"
          expect(class_enrollment.grade).to eq 45
        end
        it "converts dot separated numbers" do
          class_enrollment.grade = "6.3"
          expect(class_enrollment.grade).to eq 63
        end
        it "converts numbers without a decimal part" do
          class_enrollment.grade = "7"
          expect(class_enrollment.grade).to eq 70
        end
        it "converts numbers with a leading zero" do
          class_enrollment.grade = "08.5"
          expect(class_enrollment.grade).to eq 85
        end
        {
          "0" => 0, "10" => 100, "10,0" => 100, "8.50" => 85, "8,500" => 85, "8.00" => 80, " 8,5 " => 85,
          "\u00A08,5" => 85, "8,5\u00A0" => 85, "\u00A08,5\u00A0" => 85, ",5" => 5, "8," => 80
        }.each do |typed, grade|
          it "converts #{typed.inspect} to #{grade}" do
            class_enrollment.grade = typed
            expect(class_enrollment.grade).to eq grade
          end
        end
      end
      context "parameter is a String that is not a grade with one decimal" do
        before(:each) do
          class_enrollment.situation = ClassEnrollment::DISAPPROVED
          allow(class_enrollment).to receive(:course_has_grade).and_return(true)
        end

        [
          "6.25", "1.50.1", "5,95", "8.05", "abc", "8x", "x8", ",", ".", "-0.5", "-1", "+5", "1e1", "8,5\n9", "1.234,5",
          "+8,5", "8,\u00A05", "8\u00A0,5", "\u00A06,25\u00A0"
        ].each do |typed|
          it "refuses #{typed.inspect}, keeping the grade and what was typed" do
            class_enrollment.grade = 30
            class_enrollment.grade = typed
            expect(class_enrollment.grade).to eq 30
            expect(class_enrollment.grade_to_view_before_type_cast).to eq typed
            expect(class_enrollment).to have_error(:grade_not_typed_with_one_decimal).on :grade
          end
        end
        it "does not add the errors of a missing grade" do
          class_enrollment.disapproved_by_absence = true
          CustomVariable.create!(variable: "grade_of_disapproval_for_absence", value: "0.0")
          class_enrollment.grade = "6.25"
          class_enrollment.valid?
          expect(class_enrollment.errors.details[:grade]).to eq [{ error: :grade_not_typed_with_one_decimal }]
          expect(class_enrollment.errors.details[:disapproved_by_absence]).to be_empty
        end
        it "says that the course has no score when that is the case" do
          allow(class_enrollment).to receive(:course_has_grade).and_return(false)
          class_enrollment.grade = "abc"
          class_enrollment.valid?
          expect(class_enrollment.errors.details[:grade]).to eq [{ error: :grade_filled_for_course_without_score }]
        end
        ["2.5", "", nil, 25].each do |later|
          it "forgets the refusal when the grade becomes #{later.inspect}" do
            class_enrollment.grade = "6.25"
            class_enrollment.grade = later
            class_enrollment.valid?
            expect(class_enrollment.errors.details[:grade]).not_to include(error: :grade_not_typed_with_one_decimal)
            expect(class_enrollment.grade_to_view_before_type_cast).to eq(later.present? ? 2.5 : nil)
          end
        end
        it "forgets the refusal on reload" do
          saved = FactoryBot.create(:class_enrollment)
          saved.grade = "6.25"
          expect(saved.reload).to be_valid
          expect(saved.grade_to_view_before_type_cast).to be_nil
        end
      end
      context "parameter is a blank String" do
        it "clears the grade instead of posting a zero" do
          class_enrollment.grade = 80
          class_enrollment.grade = ""
          expect(class_enrollment.grade).to be_nil
        end
      end
    end
    describe "grade_filled?" do
      context "should return true" do
        it "when grade is not null" do
          class_enrollment.grade = 10
          expect(class_enrollment.grade_filled?).to be_truthy
        end
      end
      context "should return false" do
        it "when grade is null" do
          class_enrollment.grade = nil
          expect(class_enrollment.grade_filled?).to be_falsey
        end
      end
    end

    describe "grade_label" do
      before(:each) do
        allow(class_enrollment).to receive(:course_has_grade).and_return(true)
      end

      it "shows the grade with one decimal place" do
        class_enrollment.grade = 85
        expect(class_enrollment.grade_label).to eq "8.5"
      end
      it "ignores the request to hide a grade that counts in the GPR" do
        class_enrollment.grade = 85
        expect(class_enrollment.grade_label(false)).to eq "8.5"
      end
      it "is empty while the grade was not posted" do
        class_enrollment.grade = nil
        expect(class_enrollment.grade_label).to eq ""
      end

      context "when the grade does not count in the GPR" do
        before(:each) { class_enrollment.grade_not_count_in_gpr = true }

        it "marks the grade with an asterisk" do
          class_enrollment.grade = 85
          expect(class_enrollment.grade_label).to eq "8.5*"
        end
        it "shows only the asterisk when asked to hide the grade" do
          class_enrollment.grade = 85
          expect(class_enrollment.grade_label(false)).to eq "*"
        end
      end

      it "shows dashes when the course has no grade" do
        allow(class_enrollment).to receive(:course_has_grade).and_return(false)
        expect(class_enrollment.grade_label).to eq "--"
      end
    end

    describe "should_send_email_to_professor?" do
      let(:posted) do
        scored_course = FactoryBot.create(:course, course_type: FactoryBot.create(:course_type, has_score: true))
        FactoryBot.create(
          :class_enrollment, situation: ClassEnrollment::DISAPPROVED, grade: 20,
          course_class: FactoryBot.create(:course_class, course: scored_course)
        )
      end

      it "is true when only the grade changes" do
        posted.grade = 30
        expect(posted.should_send_email_to_professor?).to be true
      end
      it "is true when only the situation changes" do
        posted.situation = ClassEnrollment::APPROVED
        expect(posted.should_send_email_to_professor?).to be true
      end
      it "is true when only the disapproval by absence changes" do
        posted.disapproved_by_absence = true
        expect(posted.should_send_email_to_professor?).to be true
      end
      it "is false when another field changes" do
        posted.obs = "observation"
        expect(posted.should_send_email_to_professor?).to be false
      end
      it "is false for an enrollment that was not saved yet" do
        class_enrollment.situation = ClassEnrollment::DISAPPROVED
        class_enrollment.grade = 20
        expect(class_enrollment.should_send_email_to_professor?).to be false
      end
    end

    describe "set_request_status_after_destroy" do
      it "should set the class enrollment request status to valid after destroy" do
        @destroy_later << course_class = FactoryBot.create(:course_class)
        @destroy_later << enrollment = FactoryBot.create(:enrollment)
        @destroy_later << class_enrollment = FactoryBot.create(:class_enrollment, course_class: course_class, enrollment: enrollment)
        enrollment_request = FactoryBot.build(:enrollment_request, enrollment: enrollment)
        cer = enrollment_request.class_enrollment_requests.build(
          course_class: course_class,
          status: ClassEnrollmentRequest::EFFECTED,
          class_enrollment: class_enrollment
        )
        enrollment_request.save

        class_enrollment.destroy!
        cer.reload
        expect(cer.status).to eq(ClassEnrollmentRequest::INVALID)
      end
    end

    describe "class_enrollment_request_cascade" do
      it "should update course class of class enrollment request when course class of class enrollment changes" do
        @destroy_later << course_class = FactoryBot.create(:course_class)
        @destroy_later << enrollment = FactoryBot.create(:enrollment)
        @destroy_later << class_enrollment = FactoryBot.create(:class_enrollment, course_class: course_class, enrollment: enrollment)
        enrollment_request = FactoryBot.build(:enrollment_request, enrollment: enrollment)
        cer = enrollment_request.class_enrollment_requests.build(
          course_class: course_class,
          status: ClassEnrollmentRequest::EFFECTED,
          class_enrollment: class_enrollment
        )
        enrollment_request.save
        @destroy_later << course_class2 = FactoryBot.create(:course_class)

        class_enrollment.course_class = course_class2
        class_enrollment.save
        cer.reload
        expect(cer.course_class).to eq(course_class2)
      end

      it "should disassociate class enrollment from request when enrollment changes" do
        @destroy_later << course_class = FactoryBot.create(:course_class)
        @destroy_later << enrollment = FactoryBot.create(:enrollment)
        @destroy_later << class_enrollment = FactoryBot.create(:class_enrollment, course_class: course_class, enrollment: enrollment)
        enrollment_request = FactoryBot.build(:enrollment_request, enrollment: enrollment)
        cer = enrollment_request.class_enrollment_requests.build(
          course_class: course_class,
          status: ClassEnrollmentRequest::EFFECTED,
          class_enrollment: class_enrollment
        )
        enrollment_request.save
        @destroy_later << enrollment = FactoryBot.create(:enrollment)

        class_enrollment.enrollment = enrollment
        class_enrollment.save
        cer.reload
        expect(cer.class_enrollment).to eq(nil)
        expect(cer.status).to eq(ClassEnrollmentRequest::REQUESTED)
      end
    end

    describe "notify_professor" do
      it "should send email to professor when class enrollment is created" do
        @destroy_later << student = FactoryBot.create(:student, name: "ana")
        @destroy_later << professor = FactoryBot.create(:professor, name: "professor", email: "professor@example.com")
        @destroy_later << course = FactoryBot.create(:course, name: "Alquimia")
        @destroy_later << course_class = FactoryBot.create(:course_class, professor: professor, course: course, year: 2026, semester: 2)
        @destroy_later << enrollment = FactoryBot.create(:enrollment, student: student, enrollment_number: "M01")
        @destroy_later << FactoryBot.create(:class_schedule, year: course_class.year, semester: course_class.semester, period_start: 1.day.ago, enrollment_insert: 1.day.from_now, enrollment_remove: 1.day.from_now)

        @destroy_later << FactoryBot.create(:class_enrollment, course_class: course_class, enrollment: enrollment)
        deliveries = ActionMailer::Base.deliveries
        expect(deliveries.last.to).to eq([course_class.professor.email])
        expect(deliveries.last.subject).to eq("Inscrição de M01 - ana na turma Alquimia - 2026/2 foi realizada")
      end

      it "should send email to professor when class enrollment is destroyed" do
        @destroy_later << student = FactoryBot.create(:student, name: "ana")
        @destroy_later << professor = FactoryBot.create(:professor, name: "professor", email: "professor@example.com")
        @destroy_later << course = FactoryBot.create(:course, name: "Alquimia")
        @destroy_later << course_class = FactoryBot.create(:course_class, professor: professor, course: course, year: 2026, semester: 2)
        @destroy_later << enrollment = FactoryBot.create(:enrollment, student: student, enrollment_number: "M01")
        @destroy_later << FactoryBot.create(:class_schedule, year: course_class.year, semester: course_class.semester, period_start: 3.day.ago, enrollment_insert: 2.day.ago, enrollment_remove: 1.day.from_now)

        @destroy_later << class_enrollment = FactoryBot.create(:class_enrollment, course_class: course_class, enrollment: enrollment)
        class_enrollment.destroy
        deliveries = ActionMailer::Base.deliveries
        expect(deliveries.last.to).to eq([course_class.professor.email])
        expect(deliveries.last.subject).to eq("Remoção de inscrição de M01 - ana na turma Alquimia - 2026/2 foi realizada")
      end

      it "should not send email to professor when it is not on adjust period" do
        @destroy_later << student = FactoryBot.create(:student, name: "ana")
        @destroy_later << professor = FactoryBot.create(:professor, name: "professor", email: "professornaorecebe@example.com")
        @destroy_later << course = FactoryBot.create(:course, name: "Alquimia")
        @destroy_later << course_class = FactoryBot.create(:course_class, professor: professor, course: course, year: 2026, semester: 2)
        @destroy_later << enrollment = FactoryBot.create(:enrollment, student: student, enrollment_number: "M01")
        @destroy_later << FactoryBot.create(:class_schedule, year: course_class.year, semester: course_class.semester, period_start: 3.day.ago, enrollment_insert: 1.day.ago, enrollment_remove: 1.day.ago)

        @destroy_later << FactoryBot.create(:class_enrollment, course_class: course_class, enrollment: enrollment)
        deliveries = ActionMailer::Base.deliveries
        if deliveries.present?
          expect(deliveries.last.to).not_to eq([course_class.professor.email])
          expect(deliveries.last.subject).not_to eq("Inscrição de M01 - ana na turma Alquimia - 2026/2 foi realizada")
        end
      end
    end
  end
end
