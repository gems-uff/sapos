# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.
# frozen_string_literal: true

require "spec_helper"

# As etapas da matrícula: quais estão atrasadas numa data, quais aparecem para
# o aluno e que matrículas já concluíram todas. As datas são fixas e no
# passado, para que a data pedida nunca coincida com a de hoje.
RSpec.describe Enrollment, type: :model do
  let(:admission_date) { Date.new(2020, 1, 1) }
  let(:level) { FactoryBot.create(:level) }
  let(:enrollment) { FactoryBot.create(:enrollment, level: level, admission_date: admission_date) }

  # Os ids das etapas ficam longe dos de matrícula e de conclusão: com o banco
  # vazio os três começam em 1, e filtrar pelo id errado passaria por acaso.
  let!(:first_phase) { create_phase(1, id: 100_001) }
  let!(:second_phase) { create_phase(6, id: 100_002) }

  # Vence +months+ meses depois da admissão.
  def create_phase(months, phase_level: level, **attributes)
    phase = FactoryBot.create(:phase, **attributes)
    FactoryBot.create(:phase_duration, phase: phase, level: phase_level,
                                       deadline_months: months, deadline_days: 0)
    phase
  end

  def accomplish(phase, enrollment, date)
    FactoryBot.create(:accomplishment, enrollment: enrollment, phase: phase.reload, conclusion_date: date)
  end

  before(:each) { enrollment }

  describe "delayed phases of one enrollment" do
    it "returns only the phases overdue on the given date" do
      expect(enrollment.delayed_phases(date: Date.new(2020, 3, 1))).to eq([first_phase])
    end

    it "considers today when no date is given" do
      create_phase(1200)
      expect(enrollment.delayed_phases).to contain_exactly(first_phase, second_phase)
    end

    it "ignores inactive phases" do
      first_phase.update!(active: false)
      expect(enrollment.delayed_phases(date: Date.new(2020, 8, 1))).to eq([second_phase])
    end
  end

  describe "enrollments with delayed phases" do
    it "returns the enrollment only after the due date" do
      expect(Enrollment.with_delayed_phases_on(Date.new(2020, 1, 15), nil)).to eq([])
      expect(Enrollment.with_delayed_phases_on(Date.new(2020, 3, 1), nil)).to eq([enrollment.id])
    end

    it "considers today when the date is nil" do
      not_due_yet = create_phase(1200)
      expect(Enrollment.with_delayed_phases_on(nil, nil)).to eq([enrollment.id])
      expect(Enrollment.with_delayed_phases_on(nil, [not_due_yet])).to eq([])
    end

    it "considers only the given phases" do
      date = Date.new(2020, 3, 1)
      expect(Enrollment.with_delayed_phases_on(date, [first_phase])).to eq([enrollment.id])
      expect(Enrollment.with_delayed_phases_on(date, [second_phase])).to eq([])
    end

    it "returns once the enrollment with more than one delayed phase" do
      expect(Enrollment.with_delayed_phases_on(Date.new(2020, 8, 1), nil)).to eq([enrollment.id])
    end

    it "ignores inactive phases" do
      first_phase.update!(active: false)
      expect(Enrollment.with_delayed_phases_on(Date.new(2020, 3, 1), nil)).to eq([])
    end

    it "keeps the enrollment dismissed only after the given date" do
      FactoryBot.create(:dismissal, enrollment: enrollment, date: Date.new(2020, 5, 1))
      expect(Enrollment.with_delayed_phases_on(Date.new(2020, 3, 1), nil)).to eq([enrollment.id])
      expect(Enrollment.with_delayed_phases_on(Date.new(2020, 6, 1), nil)).to eq([])
    end
  end

  describe "enrollments with all phases accomplished" do
    let(:date) { Date.new(2020, 12, 1) }

    it "does not return the enrollment that accomplished only part of the phases" do
      accomplish(first_phase, enrollment, Date.new(2020, 2, 1))
      expect(Enrollment.with_all_phases_accomplished_on(date)).to eq([])
    end

    it "returns the enrollment that accomplished the phases of its level, whatever other levels require" do
      create_phase(1, phase_level: FactoryBot.create(:level))
      accomplish(first_phase, enrollment, Date.new(2020, 2, 1))
      accomplish(second_phase, enrollment, Date.new(2020, 6, 1))
      expect(Enrollment.with_all_phases_accomplished_on(date)).to eq([enrollment.id])
    end

    it "does not require the inactive phases" do
      accomplish(first_phase, enrollment, Date.new(2020, 2, 1))
      second_phase.update!(active: false)
      expect(Enrollment.with_all_phases_accomplished_on(date)).to eq([enrollment.id])
    end

    it "still requires the active phases when an inactive one was accomplished" do
      accomplish(second_phase, enrollment, Date.new(2020, 2, 1))
      second_phase.reload.update!(active: false)
      expect(Enrollment.with_all_phases_accomplished_on(date)).to eq([])
    end

    it "returns the enrollment of a level whose phases are all inactive" do
      [first_phase, second_phase].each { |phase| phase.update!(active: false) }
      expect(Enrollment.with_all_phases_accomplished_on(date)).to eq([enrollment.id])
    end
  end

  describe "phases shown to the student" do
    it "includes the active phases, accomplished or not, and the inactive ones only when accomplished" do
      inactive_accomplished = create_phase(2)
      inactive_pending = create_phase(3)
      accomplish(first_phase, enrollment, Date.new(2020, 2, 1))
      accomplish(inactive_accomplished, enrollment, Date.new(2020, 2, 1))
      [inactive_accomplished, inactive_pending].each { |phase| phase.reload.update!(active: false) }

      expect(enrollment.completed_or_active_phase_completions.map(&:phase))
        .to contain_exactly(first_phase, second_phase, inactive_accomplished)
    end
  end
end
