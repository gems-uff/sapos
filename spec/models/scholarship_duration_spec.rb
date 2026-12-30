# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.
# frozen_string_literal: true

require "spec_helper"

RSpec.configure do |c|
  c.include DateHelpers
end

RSpec.describe ScholarshipDuration, type: :model do
  it { should be_able_to_be_destroyed }
  it { should have_many(:scholarship_suspensions).dependent(:destroy) }

  before(:all) do
    @destroy_later = []
  end
  after(:each) do
    @destroy_later.each(&:delete)
    @destroy_later.clear
  end

  let(:start_date) { middle_of_month 3.months.ago.to_date }
  let(:end_date) { middle_of_month 3.months.from_now.to_date }
  let(:level) { FactoryBot.build(:level) }
  let(:enrollment) { FactoryBot.build(:enrollment, level: level) }
  let(:scholarship) { FactoryBot.build(:scholarship, start_date: start_date, end_date: end_date, level: level) }
  let(:scholarship_duration) do
    scholarship.scholarship_durations.build(
      start_date: start_date,
      end_date: end_date,
      enrollment: enrollment
    )
  end
  subject { scholarship_duration }
  describe "Validations" do
    it { should be_valid }
    it { should belong_to(:scholarship).required(true) }
    it { should belong_to(:enrollment).required(true) }
    it { should validate_presence_of(:start_date) }
    it { should accept_a_month_year_assignment_of(:start_date, presence: true) }
    it { should accept_a_month_year_assignment_of(:end_date) }
    it { should accept_a_month_year_assignment_of(:cancel_date) }

    describe "enrollment" do
      context "should have error taken when" do
        it "enrollment has other active scholarship" do
          @destroy_later << FactoryBot.create(:scholarship_duration, enrollment: enrollment, scholarship: scholarship,
                                                                     start_date: start_date, end_date: end_date)
          expect(scholarship_duration).to have_error(:enrollment_and_scholarship_uniqueness).on :enrollment
        end
      end
    end
    describe "start_date" do
      context "should be valid when" do
        it "is after scholarship start date" do
          scholarship_duration.start_date = start_date + 1.month
          expect(scholarship_duration).to have(0).errors_on :start_date
        end
        it "is before scholarship end date" do
          scholarship_duration.start_date = end_date - 2.months
          scholarship_duration.end_date = end_date - 1.month
          expect(scholarship_duration).to have(0).errors_on :start_date
        end
      end
      context "should have error start_date_after_end_date when" do
        it "is after end date" do
          scholarship_duration.start_date = end_date - 1.month
          scholarship_duration.end_date = end_date - 2.months
          expect(scholarship_duration).to have_error(:start_date_after_end_date).on :start_date
        end
      end
      context "should have error start_date_before_scholarship_start_date when" do
        it "is before scholarship start date" do
          scholarship_duration.start_date = start_date - 1.month
          expect(scholarship_duration).to have_error(:start_date_before_scholarship_start_date).on :start_date
        end
      end
    end
    describe "end_date" do
      context "is valid and greater than scholarship.end_date" do
        it "there must be a cancel_date less than or equal scholarship.end_date" do
          scholarship_duration.end_date = scholarship.end_date + 1.month
          scholarship_duration.cancel_date = scholarship.end_date
          expect(scholarship_duration).to have(0).errors_on :end_date
        end
      end
      context "should have error end_date_after_scholarship_end_date when" do
        it "is after the scholarship end date and there is no cancel_date" do
          scholarship_duration.end_date = scholarship.end_date + 1.month
          scholarship_duration.cancel_date = nil
          expect(scholarship_duration).to have_error(:end_date_after_scholarship_end_date).on :end_date
        end
      end
    end
    describe "cancel_date" do
      context "should have error cancel_date_before_start_date when" do
        it "is before the start date" do
          scholarship_duration.cancel_date = scholarship.start_date - 1.month
          expect(scholarship_duration).to have_error(:cancel_date_before_start_date).on :cancel_date
        end
      end
      context "should have error cancel_date_after_end_date when" do
        it "is after the end date" do
          scholarship_duration.end_date = end_date - 1.month
          scholarship_duration.cancel_date = end_date
          expect(scholarship_duration).to have_error(:cancel_date_after_end_date).on :cancel_date
        end
        it "is after the scholarship end date" do
          scholarship_duration.cancel_date = end_date + 2.months
          expect(scholarship_duration).to have_error(:cancel_date_after_scholarship_end_date).on :cancel_date
        end
      end
    end
    describe "boundaries of the scholarship" do
      it "refuses a cancel date after the scholarship end date even when it is before the end date" do
        scholarship_duration.end_date = end_date + 3.months
        scholarship_duration.cancel_date = end_date + 2.months
        expect(scholarship_duration).to have_error(:cancel_date_after_scholarship_end_date).on :cancel_date
      end
      it "accepts any end date when the scholarship has no end date" do
        scholarship.end_date = nil
        scholarship_duration.end_date = end_date + 10.years
        expect(scholarship_duration).to be_valid
      end
      it "accepts any cancel date up to the end date when the scholarship has no end date" do
        scholarship.end_date = nil
        scholarship_duration.end_date = end_date + 10.years
        scholarship_duration.cancel_date = end_date + 9.years
        expect(scholarship_duration).to be_valid
      end
      # O formulário da bolsa valida as alocações junto com ela.
      it "does not complain about the start date when the scholarship start date is blank" do
        scholarship.start_date = nil
        expect(scholarship_duration).to have(0).errors_on :start_date
      end
    end
    describe "if_scholarship_is_not_with_another_student" do
      context "should return the expected error when" do
        it "has an old scholarship that ends after the new scholarship starts" do
          scholarship.update(end_date: end_date + 2.months)
          @destroy_later << scholarship if scholarship.save
          @destroy_later << FactoryBot.create(
            :scholarship_duration, enrollment: enrollment, scholarship: scholarship,
                                   start_date: start_date, end_date: end_date + 2.months
          )
          scholarship_duration.start_date = end_date
          scholarship_duration.end_date = end_date + 5.months
          expect(scholarship_duration).to have_error(:start_date_before_scholarship_end_date).on :start_date
        end
        it "has an old scholarship that was canceled after the new scholarship starts" do
          scholarship.update(end_date: end_date + 2.months)
          @destroy_later << scholarship if scholarship.save
          @destroy_later << FactoryBot.create(
            :scholarship_duration, enrollment: enrollment, scholarship: scholarship,
                                   start_date: start_date, end_date: end_date + 2.months,
                                   cancel_date: end_date + 1.month
          )
          scholarship_duration.start_date = end_date
          scholarship_duration.end_date = end_date + 5.months
          expect(scholarship_duration).to have_error(:start_date_before_scholarship_cancel_date).on :start_date
        end
        it "has an new scholarship that starts before the scholarship ends" do
          scholarship.update(end_date: end_date + 2.months)
          @destroy_later << scholarship if scholarship.save
          @destroy_later << FactoryBot.create(
            :scholarship_duration, enrollment: enrollment, scholarship: scholarship,
                                   start_date: end_date, end_date: end_date + 2.months
          )
          scholarship_duration.start_date = start_date
          scholarship_duration.end_date = end_date + 1.month
          expect(scholarship_duration).to have_error(:scholarship_start_date_after_end_or_cancel_date).on :end_date
        end
        it "has an new scholarship that is canceled before the scholarship ends" do
          scholarship.update(end_date: end_date + 2.months)
          @destroy_later << scholarship if scholarship.save
          @destroy_later << FactoryBot.create(
            :scholarship_duration, enrollment: enrollment, scholarship: scholarship,
                                   start_date: end_date, end_date: end_date + 2.months
          )
          scholarship_duration.end_date = end_date + 2.months
          scholarship_duration.cancel_date = end_date + 1.month
          expect(scholarship_duration).to have_error(:scholarship_start_date_after_end_or_cancel_date).on :cancel_date
        end
      end
    end
  end
  describe "Methods" do
    describe "student_has_other_scholarship_duration" do
      context "should return true when" do
        it "has an old scholarship that ends after the new scholarship starts" do
          @destroy_later << FactoryBot.create(
            :scholarship_duration, enrollment: enrollment, scholarship: scholarship,
                                   start_date: start_date, end_date: end_date
          )
          expect(scholarship_duration.student_has_other_scholarship_duration).to be_truthy
        end
        it "has an old scholarship that was canceled after the new scholarship starts" do
          scholarship.update(end_date: end_date + 2.months)
          @destroy_later << scholarship if scholarship.save
          @destroy_later << FactoryBot.create(
            :scholarship_duration, enrollment: enrollment, scholarship: scholarship,
                                   start_date: start_date, end_date: end_date + 2.months,
                                   cancel_date: end_date + 1.month
          )
          @destroy_later << scholarship_duration.scholarship = FactoryBot.create(
            :scholarship, start_date: end_date, end_date: end_date + 5.months
          )
          scholarship_duration.start_date = end_date
          scholarship_duration.end_date = end_date + 5.months
          expect(scholarship_duration.student_has_other_scholarship_duration).to be_truthy
        end
        it "has an new scholarship that starts before the scholarship ends" do
          scholarship.update(end_date: end_date + 2.months)
          @destroy_later << scholarship if scholarship.save
          @destroy_later << FactoryBot.create(
            :scholarship_duration, enrollment: enrollment, scholarship: scholarship,
                                   start_date: start_date, end_date: end_date + 2.months
          )
          @destroy_later << scholarship_duration.scholarship = FactoryBot.create(
            :scholarship, start_date: start_date, end_date: end_date + 1.month
          )
          scholarship_duration.end_date = end_date + 1.month
          expect(scholarship_duration.student_has_other_scholarship_duration).to be_truthy
        end

        it "has an new scholarship that is canceled before the scholarship ends" do
          scholarship.update(end_date: end_date + 2.months)
          @destroy_later << scholarship if scholarship.save
          @destroy_later << FactoryBot.create(
            :scholarship_duration, enrollment: enrollment, scholarship: scholarship,
                                   start_date: start_date, end_date: end_date + 2.months
          )
          @destroy_later << scholarship_duration.scholarship = FactoryBot.create(
            :scholarship, start_date: start_date, end_date: end_date + 2.months
          )
          scholarship_duration.end_date = end_date + 2.months
          scholarship_duration.cancel_date = end_date + 1.month
          expect(scholarship_duration.student_has_other_scholarship_duration).to be_truthy
        end
      end
    end
    describe "to_label" do
      it "should return the expected string" do
        scholarship_duration.start_date = start_date
        scholarship_duration.end_date = end_date
        expect(scholarship_duration.to_label).to eql("#{I18n.localize(start_date, format: :monthyear)} - "\
                                                     "#{I18n.localize(end_date, format: :monthyear)}")
      end
      it "shows only the start when there is no end date" do
        scholarship_duration.start_date = start_date
        scholarship_duration.end_date = nil
        expect(scholarship_duration.to_label).to eq(I18n.localize(start_date, format: :monthyear))
      end
      it "is empty when there are no dates" do
        scholarship_duration.start_date = nil
        scholarship_duration.end_date = nil
        expect(scholarship_duration.to_label).to eq("")
      end
    end
    # O aviso que cita o mês em que a alocação anterior termina.
    def unfinished_warning(date)
      I18n.t(
        "activerecord.errors.models.scholarship_duration.unfinished_scholarship",
        end_date: I18n.l(date, format: :monthyear)
      )
    end

    describe "warning_message" do
      it "should return nil when everything is alright" do
        scholarship.update(end_date: end_date + 5.months)
        @destroy_later << scholarship if scholarship.save
        @destroy_later << FactoryBot.create(
          :scholarship_duration, enrollment: enrollment, scholarship: scholarship,
                                 start_date: end_date, end_date: end_date + 2.months,
                                 cancel_date: end_date + 2.months
        )
        scholarship_duration.start_date = end_date + 3.months
        scholarship_duration.end_date = end_date + 5.months
        expect(scholarship_duration.warning_message).to be_nil
      end

      it "should return unfinished scholarship warning when there is an unfinished scholarship" do
        scholarship.update(end_date: end_date + 5.months)
        @destroy_later << scholarship if scholarship.save
        @destroy_later << FactoryBot.create(
          :scholarship_duration, enrollment: enrollment, scholarship: scholarship,
                                 start_date: end_date, end_date: end_date + 2.months
        )
        scholarship_duration.start_date = end_date + 3.months
        scholarship_duration.end_date = end_date + 5.months
        expect(scholarship_duration.warning_message).to eq(unfinished_warning(end_date + 2.months))
      end
    end
    describe "warning about an unfinished allocation" do
      # Alocação sem data de encerramento, de outro aluno, na bolsa dada.
      def open_allocation(of:, from:, to:)
        FactoryBot.create(
          :scholarship_duration, enrollment: FactoryBot.create(:enrollment, level: of.level),
                                 scholarship: of, start_date: from, end_date: to
        )
      end

      it "ignores the allocation that starts later" do
        open_allocation(of: scholarship, from: end_date - 1.month, to: end_date)
        scholarship_duration.end_date = end_date - 3.months
        expect(scholarship_duration.warning_message).to be_nil
      end
      it "ignores the allocation of another scholarship" do
        scholarship.save!
        other_scholarship = FactoryBot.create(:scholarship, start_date: start_date, end_date: end_date, level: level)
        open_allocation(of: other_scholarship, from: start_date, to: end_date)
        scholarship_duration.start_date = start_date + 1.month
        expect(scholarship_duration.warning_message).to be_nil
      end
      it "ignores the allocation itself once it is saved" do
        scholarship_duration.save!
        expect(scholarship_duration.warning_message).to be_nil
      end
      it "warns about the previous allocation once the new one is saved" do
        open_allocation(of: scholarship, from: start_date, to: start_date + 1.month)
        scholarship_duration.start_date = start_date + 3.months
        scholarship_duration.save!
        expect(scholarship_duration.warning_message).to eq(unfinished_warning(start_date + 1.month))
      end
      # Fora da ordem das datas, para nenhuma das pontas da lista ser a certa.
      it "cites the allocation that ends last when more than one is unfinished" do
        open_allocation(of: scholarship, from: start_date + 1.month, to: start_date + 1.month)
        open_allocation(of: scholarship, from: start_date + 2.months, to: start_date + 3.months)
        open_allocation(of: scholarship, from: start_date, to: start_date)
        scholarship_duration.start_date = start_date + 4.months
        expect(scholarship_duration.warning_message).to eq(unfinished_warning(start_date + 3.months))
      end
    end
    describe "last_date" do
      it "should return end_date.end_of_month if there is no cancel_date" do
        scholarship_duration.end_date = end_date + 2.months
        expect(scholarship_duration.last_date).to eq((end_date + 2.months).end_of_month)
      end
      it "should return cancel_date.end_of_month if there is a cancel_date" do
        scholarship_duration.end_date = end_date + 2.months
        scholarship_duration.cancel_date = end_date + 1.month
        expect(scholarship_duration.last_date).to eq((end_date + 1.months).end_of_month)
      end
    end
    describe "was_cancelled?" do
      it "should return false if there is no cancel_date" do
        scholarship_duration.end_date = end_date + 2.months
        scholarship_duration.cancel_date = nil
        expect(scholarship_duration.was_cancelled?).to eq(false)
      end
      it "should return false if cancel_date == end_date" do
        scholarship_duration.end_date = end_date + 2.months
        scholarship_duration.cancel_date = end_date + 2.months
        expect(scholarship_duration.was_cancelled?).to eq(false)
      end
      it "should return true if cancel_date != end_date" do
        scholarship_duration.end_date = end_date + 2.months
        scholarship_duration.cancel_date = end_date + 1.month
        expect(scholarship_duration.was_cancelled?).to eq(true)
      end
    end
    describe "day_of" do
      it "should return the date as a YYYYMMDD integer" do
        date = Date.new(2023, 5, 15)
        expect(scholarship_duration.day_of(date)).to eq(20230515)
      end
    end

    describe "update_end_and_cancel_dates" do
      it "normalizes end_date to end of month" do
        scholarship_duration.end_date = Date.new(2023, 5, 10)
        scholarship_duration.cancel_date = nil
        scholarship_duration.update_end_and_cancel_dates
        expect(scholarship_duration.end_date).to eq(Date.new(2023, 5, 31))
      end

      it "normalizes cancel_date to end of month when present" do
        scholarship_duration.end_date = Date.new(2023, 5, 31)
        scholarship_duration.cancel_date = Date.new(2023, 3, 15)
        scholarship_duration.update_end_and_cancel_dates
        expect(scholarship_duration.cancel_date).to eq(Date.new(2023, 3, 31))
      end

      it "does not change cancel_date when it is nil" do
        scholarship_duration.cancel_date = nil
        scholarship_duration.update_end_and_cancel_dates
        expect(scholarship_duration.cancel_date).to be_nil
      end
    end

    describe "update_end_date" do
      it "sets end_date to minimum between enrollment level duration and scholarship end_date" do
        enrollment.admission_date = Date.new(2020, 1, 1)
        scholarship_duration.update_end_date
        expected = (Date.new(2020, 1, 1) + 47.months).end_of_month
        expect(scholarship_duration.end_date).to eq(expected)
      end

      context "with the student admitted in January 2020 and the scholarship until December 2030" do
        before(:each) do
          enrollment.admission_date = Date.new(2020, 1, 1)
          scholarship.end_date = Date.new(2030, 12, 31)
          scholarship_duration.end_date = nil
        end

        it "uses the scholarship end date when it comes before the end of the course" do
          scholarship.end_date = Date.new(2021, 6, 30)
          scholarship_duration.update_end_date
          expect(scholarship_duration.end_date).to eq(Date.new(2021, 6, 30))
        end
        it "uses the end of the course when the scholarship has no end date" do
          scholarship.end_date = nil
          scholarship_duration.update_end_date
          expect(scholarship_duration.end_date).to eq(Date.new(2023, 12, 31))
        end
        it "uses the scholarship end date when the enrollment has no level yet" do
          enrollment.level = nil
          scholarship_duration.update_end_date
          expect(scholarship_duration.end_date).to eq(Date.new(2030, 12, 31))
        end
        # The request of the enrollment subform gets here without the admission
        # date; the page itself does not offer it blank.
        it "uses the scholarship end date when the enrollment has no admission date yet", pending: "issue #734" do
          enrollment.admission_date = nil
          scholarship_duration.update_end_date
          expect(scholarship_duration.end_date).to eq(Date.new(2030, 12, 31))
        end
        it "uses the scholarship end date when the level has no default duration" do
          level.default_duration = 0
          scholarship_duration.update_end_date
          expect(scholarship_duration.end_date).to eq(Date.new(2030, 12, 31))
        end
        it "counts the admission month in a course of two months" do
          level.default_duration = 2
          scholarship_duration.update_end_date
          expect(scholarship_duration.end_date).to eq(Date.new(2020, 2, 29))
        end
      end
    end

    # O formulário de alocação nova abre com estas datas.
    describe "initial dates of the form" do
      include ActiveSupport::Testing::TimeHelpers

      it "suggests the first day of next month when there is no start date" do
        travel_to(Time.zone.local(2024, 12, 17, 10)) do
          scholarship_duration.start_date = nil
          scholarship_duration.init
          expect(scholarship_duration.start_date).to eq(Date.new(2025, 1, 1))
        end
      end
      it "keeps the given start date" do
        scholarship_duration.start_date = Date.new(2024, 3, 1)
        scholarship_duration.init
        expect(scholarship_duration.start_date).to eq(Date.new(2024, 3, 1))
      end
      it "suggests the end date" do
        enrollment.admission_date = Date.new(2020, 1, 1)
        scholarship.end_date = Date.new(2021, 6, 30)
        scholarship_duration.init
        expect(scholarship_duration.end_date).to eq(Date.new(2021, 6, 30))
      end
    end

    describe "scholarship_level_equals_enrollment_level" do
      context "should add an error when" do
        it "scholarship level differs from enrollment level" do
          @destroy_later << other_level = FactoryBot.create(:level)
          @destroy_later << other_scholarship = FactoryBot.create(:scholarship, level: other_level,
                                                                                start_date: start_date,
                                                                                end_date: end_date)
          scholarship_duration.scholarship = other_scholarship
          expect(scholarship_duration).to have_error(:the_levels_of_scholarship_and_enrollment_are_different).on :scholarship
        end
      end

      context "should not add an error when" do
        it "scholarship level equals enrollment level" do
          expect(scholarship_duration).to have(0).errors_on :scholarship
        end
      end
    end

    describe "active?" do
      it "should return false if date is after end_date" do
        scholarship_duration.end_date = end_date + 2.months
        scholarship_duration.cancel_date = nil
        expect(scholarship_duration.active?(date: end_date + 4.months)).to eq(false)
      end
      it "should return true if date is in the month of cancel_date" do
        scholarship_duration.end_date = end_date + 2.months
        scholarship_duration.cancel_date = end_date + 1.month
        cancel_month = scholarship_duration.cancel_date.all_month
        expect(scholarship_duration.active?(date: cancel_month.first)).to eq(true)
        expect(scholarship_duration.active?(date: cancel_month.last)).to eq(true)
        expect(scholarship_duration.active?(date: cancel_month.last + 1.day)).to eq(false)
      end
      it "should return false if date < start_date" do
        scholarship_duration.start_date = end_date
        scholarship_duration.end_date = end_date + 2.months
        scholarship_duration.cancel_date = end_date + 2.months
        expect(scholarship_duration.active?(date: end_date - 1.month)).to eq(false)
      end
      it "should return true if date < cancel_date" do
        scholarship_duration.end_date = end_date + 2.months
        scholarship_duration.cancel_date = end_date + 1.month
        expect(scholarship_duration.active?(date: end_date.end_of_month)).to eq(true)
      end
      it "is active until the last day of the end month" do
        scholarship_duration.cancel_date = nil
        expect(scholarship_duration.active?(date: end_date.end_of_month)).to eq(true)
        expect(scholarship_duration.active?(date: end_date.end_of_month + 1.day)).to eq(false)
      end
      it "is active during the whole last day, when asked with a time" do
        scholarship_duration.cancel_date = nil
        expect(scholarship_duration.active?(date: end_date.end_of_month.in_time_zone + 10.hours)).to eq(true)
      end
      it "is active since the first day of the start month" do
        first_day = start_date.beginning_of_month
        expect(scholarship_duration.active?(date: first_day)).to eq(true)
        expect(scholarship_duration.active?(date: first_day - 1.day)).to eq(false)
      end
      it "asks about today when no date is given" do
        expect(scholarship_duration.active?).to eq(true)
        scholarship_duration.end_date = 1.month.ago.to_date
        expect(scholarship_duration.active?).to eq(false)
      end
    end
    # O início é gravado no dia 1 e o fim no último dia do mês; aqui as datas
    # caem no meio do mês, e o resultado é o mesmo em qualquer dia dele.
    describe "continues_after_month_of?" do
      def answers(month)
        [month.beginning_of_month, month.end_of_month].map do |day|
          scholarship_duration.continues_after_month_of?(day)
        end
      end

      it "is false before the start month" do
        expect(answers(start_date - 1.month)).to eq([false, false])
      end
      it "is true from the start month to the month before the end" do
        expect(answers(start_date)).to eq([true, true])
        expect(answers(end_date - 1.month)).to eq([true, true])
      end
      it "counts the start month even when the start is its last day" do
        scholarship_duration.start_date = start_date.end_of_month
        expect(answers(start_date)).to eq([true, true])
      end
      it "is false in the end month and after it" do
        expect(answers(end_date)).to eq([false, false])
        expect(answers(end_date + 1.month)).to eq([false, false])
      end
      it "takes the cancel month as the end, when there is one" do
        scholarship_duration.cancel_date = end_date - 2.months
        expect(answers(end_date - 3.months)).to eq([true, true])
        expect(answers(end_date - 2.months)).to eq([false, false])
      end
      # Alocação ainda em validação: quem acusa a falta é a presença da data.
      it "is false without the start date" do
        scholarship_duration.start_date = nil
        expect(answers(start_date)).to eq([false, false])
      end
      it "is false without any end" do
        scholarship_duration.end_date = nil
        expect(answers(start_date)).to eq([false, false])
      end
      it "answers by the cancel month when only the end date is missing" do
        scholarship_duration.end_date = nil
        scholarship_duration.cancel_date = end_date - 2.months
        expect(answers(end_date - 3.months)).to eq([true, true])
        expect(answers(end_date - 2.months)).to eq([false, false])
      end
    end
  end
end
