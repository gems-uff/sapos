# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

RSpec.describe Advisement, type: :model do
  it "should be able to be destroyed" do
    level = FactoryBot.create(:level)
    professor = FactoryBot.create(:professor)
    enrollment = FactoryBot.create(:enrollment, level: level)
    FactoryBot.create(:advisement_authorization, professor: professor, level: level)
    advisement = FactoryBot.create(:advisement, professor: professor, enrollment: enrollment)
    expect { advisement.destroy }.not_to raise_error
    expect(advisement.destroyed?).to be true
    [level, professor, enrollment].each(&:delete)
  end

  before(:all) do
    @destroy_later = []
  end
  after(:each) do
    @destroy_later.each(&:delete)
    @destroy_later.clear
  end

  let(:level) { FactoryBot.build(:level) }
  let(:professor) do
    prof = FactoryBot.build(:professor)
    prof.advisement_authorizations.build(level: level, start_date: Date.current)
    prof
  end
  let(:enrollment) { FactoryBot.build(:enrollment, level: level) }
  let(:advisement) do
    Advisement.new(
      professor: professor,
      enrollment: enrollment,
      main_advisor: true
    )
  end
  subject { advisement }

  def create_accredited_professor(level, **attributes)
    professor = FactoryBot.create(:professor, **attributes)
    FactoryBot.create(:advisement_authorization, professor: professor, level: level)
    professor
  end

  describe "Validations" do
    it { should be_valid }
    it { should belong_to(:professor).required(true) }
    it { should belong_to(:enrollment).required(true) }
    it { should validate_uniqueness_of(:professor).scoped_to(:enrollment_id).with_message(:advisement_professor_uniqueness) }

    describe "main_advisor" do
      context "should be valid when" do
        it "have other advisor" do
          allow(advisement).to receive(:enrollment_has_advisors).and_return(true)
          advisement.main_advisor = nil
          expect(advisement).to have(0).errors_on :main_advisor
        end
        it "does not have other advisor and main_advisor is true" do
          allow(advisement).to receive(:enrollment_has_advisors).and_return(false)
          advisement.main_advisor = true
          expect(advisement).to have(0).errors_on :main_advisor
        end
      end
    end

    describe "enrollment_has_main_advisor" do
      it "should have error when no advisor is main advisor" do
        @destroy_later << level = FactoryBot.create(:level)
        @destroy_later << professor1 = FactoryBot.create(:professor)
        @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
        @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor1, level: level)
        advisement = Advisement.new(professor: professor1, enrollment: enrollment, main_advisor: false)
        expect(advisement).to have_error(:main_advisor_required).on(:base)
      end

      it "should have error when more than one advisor is main advisor" do
        @destroy_later << level = FactoryBot.create(:level)
        @destroy_later << professor1 = FactoryBot.create(:professor)
        @destroy_later << professor2 = FactoryBot.create(:professor)
        @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
        @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor1, level: level)
        @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor2, level: level)
        @destroy_later << FactoryBot.create(:advisement, professor: professor1, enrollment: enrollment, main_advisor: true)
        enrollment.reload
        advisement = Advisement.new(professor: professor2, enrollment: enrollment, main_advisor: true)
        expect(advisement).to have_error(:main_advisor_uniqueness).on(:base)
      end
    end

    describe "main advisor among the other advisements of the enrollment" do
      before(:each) do
        @level = FactoryBot.create(:level)
        @enrollment = FactoryBot.create(:enrollment, level: @level)
        @main = FactoryBot.create(:advisement, enrollment: @enrollment, main_advisor: true,
                                               professor: create_accredited_professor(@level))
        @co_advisement = FactoryBot.create(:advisement, enrollment: @enrollment.reload, main_advisor: false,
                                                        professor: create_accredited_professor(@level))
        @enrollment.reload
      end

      it "should count only once the new advisement built from the enrollment" do
        enrollment = FactoryBot.create(:enrollment, level: @level)
        advisement = enrollment.advisements.build(professor: @main.professor, main_advisor: true)
        expect(advisement).to have(0).errors_on(:base)
      end

      it "should have error when a co-advisement moves to an enrollment without advisors" do
        @co_advisement.enrollment = FactoryBot.create(:enrollment, level: @level)
        expect(@co_advisement).to have_error(:main_advisor_required).on(:base)
      end

      it "should have error when the main advisement is marked for removal" do
        expect(@enrollment.advisements.find { |a| a == @co_advisement }).to have(0).errors_on(:base)
        @enrollment.advisements.find { |a| a == @main }.mark_for_destruction
        expect(@enrollment.advisements.find { |a| a == @co_advisement })
          .to have_error(:main_advisor_required).on(:base)
      end

      # Matrícula que já tem dois principais gravados: o erro é de quem é
      # principal, e a coorientação continua editável.
      it "should blame only the main advisements when the enrollment has two of them" do
        second_main = FactoryBot.create(:advisement, enrollment: @enrollment, main_advisor: false,
                                                     professor: create_accredited_professor(@level))
        second_main.update_column(:main_advisor, true)

        expect(Advisement.find(second_main.id)).to have_error(:main_advisor_uniqueness).on(:base)
        expect(Advisement.find(@co_advisement.id)).to have(0).errors_on(:base)
      end
    end

    describe "enrollment_has_authorized_advisor" do
      it "should have error when advisor does not have authorization at enrollment level" do
        @destroy_later << level = FactoryBot.create(:level)
        @destroy_later << professor1 = FactoryBot.create(:professor)
        @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
        advisement = Advisement.new(professor: professor1, enrollment: enrollment, main_advisor: true)
        expect(advisement).to have_error(:no_advisor_with_level).on(:base)
      end

      it "should not have error when the enrollment has no level yet" do
        advisement = Advisement.new(professor: FactoryBot.create(:professor), main_advisor: true,
                                    enrollment: FactoryBot.build(:enrollment, level: nil))
        expect(advisement).to have(0).errors_on(:base)
      end

      it "should have error when the advisor's authorization at the level has been closed (de-accredited)" do
        @destroy_later << level = FactoryBot.create(:level)
        @destroy_later << professor1 = FactoryBot.create(:professor)
        @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
        @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor1, level: level,
                                            start_date: Date.current - 2.days, end_date: Date.current - 1.day)
        advisement = Advisement.new(professor: professor1, enrollment: enrollment, main_advisor: true)
        expect(advisement).to have_error(:no_advisor_with_level).on(:base)
      end

      # Decisão da revisão do PR #690: aluno desligado não fica isento, a regra
      # é avaliada no mês do desligamento. O credenciamento pode ter sido
      # encerrado depois sem afetar a matrícula arquivada, mas ela não aceita
      # orientador que não era credenciado quando o aluno saiu -- nem matrícula
      # com desligamento futuro deixa de ser checada.
      describe "on a dismissed enrollment" do
        before(:each) do
          @destroy_later << @level = FactoryBot.create(:level)
          @destroy_later << @professor1 = FactoryBot.create(:professor)
          @destroy_later << @enrollment = FactoryBot.create(:enrollment, level: @level)
          admission = @enrollment.admission_date
          @destroy_later << FactoryBot.create(:advisement_authorization, professor: @professor1, level: @level,
                                              start_date: admission - 1.year, end_date: admission + 10.days)
        end

        def advisement_dismissed_on(date)
          @destroy_later << FactoryBot.create(:dismissal, enrollment: @enrollment, date: date)
          @enrollment.reload
          Advisement.new(professor: @professor1, enrollment: @enrollment, main_advisor: true)
        end

        it "should not have error when the advisor was accredited on the dismissal date, though closed since" do
          advisement = advisement_dismissed_on(@enrollment.admission_date + 5.days)
          expect(advisement).to have(0).errors_on(:base)
        end

        it "should have error when the advisor's accreditation had ended before the dismissal date" do
          advisement = advisement_dismissed_on(@enrollment.admission_date + 4.years)
          expect(advisement).to have_error(:no_advisor_with_level).on(:base)
        end
      end

      it "should not have error when the accreditation validation is disabled" do
        @destroy_later << CustomVariable.create!(variable: :enable_advisor_accreditation_validation, value: "no")
        @destroy_later << level = FactoryBot.create(:level)
        @destroy_later << professor1 = FactoryBot.create(:professor)
        @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
        advisement = Advisement.new(professor: professor1, enrollment: enrollment, main_advisor: true)
        expect(advisement).to have(0).errors_on(:base)
      end

      # A validação relê do banco as orientações da matrícula, e lá a
      # orientação em edição ainda tem o professor antigo. Sem pôr a versão em
      # memória no lugar, era ele que satisfazia a regra: pela tela de
      # Orientações, trocar o único orientador credenciado por um que não é
      # passava sem erro, e a matrícula só acusava na próxima edição dela.
      it "should have error when the only accredited advisor is replaced by one not accredited at the level" do
        @destroy_later << level = FactoryBot.create(:level)
        @destroy_later << accredited = FactoryBot.create(:professor)
        @destroy_later << other = FactoryBot.create(:professor)
        @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
        @destroy_later << FactoryBot.create(:advisement_authorization, professor: accredited, level: level)
        @destroy_later << FactoryBot.create(:advisement, professor: accredited, enrollment: enrollment, main_advisor: true)

        advisement = Advisement.find_by(enrollment: enrollment)
        advisement.professor = other
        expect(advisement).to have_error(:no_advisor_with_level).on(:base)
      end
    end

    describe "verify_research_area_with_advisors" do
      it "should have error when advisor research area is different from enrollment" do
        @destroy_later << level = FactoryBot.create(:level)
        @destroy_later << research_area1 = FactoryBot.create(:research_area)
        @destroy_later << research_area2 = FactoryBot.create(:research_area)
        @destroy_later << professor1 = FactoryBot.create(:professor)
        @destroy_later << FactoryBot.create(:professor_research_area, professor: professor1, research_area: research_area1)
        @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level, research_area: research_area2)
        @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor1, level: level)
        advisement = Advisement.new(professor: professor1, enrollment: enrollment, main_advisor: true)
        expect(advisement).to have_error(:research_area_different_from_professors).on(:base)
      end

      it "should not have error when another advisor of the enrollment is in the research area" do
        level = FactoryBot.create(:level)
        research_area = FactoryBot.create(:research_area)
        in_area = create_accredited_professor(level)
        FactoryBot.create(:professor_research_area, professor: in_area, research_area: research_area)
        enrollment = FactoryBot.create(:enrollment, level: level, research_area: research_area)
        FactoryBot.create(:advisement, professor: in_area.reload, enrollment: enrollment, main_advisor: true)

        co_advisement = Advisement.new(professor: create_accredited_professor(level),
                                       enrollment: enrollment.reload, main_advisor: false)
        expect(co_advisement).to have(0).errors_on(:base)
      end

      describe "with a professor missing" do
        before(:each) do
          level = FactoryBot.create(:level)
          @enrollment = FactoryBot.create(:enrollment, level: level, research_area: FactoryBot.create(:research_area))
          @out_of_area = create_accredited_professor(level)
        end

        it "should only ask for the professor" do
          advisement = Advisement.new(enrollment: @enrollment, main_advisor: true)
          expect(advisement).to have_error(:blank).on(:professor)
          expect(advisement.errors.details[:base]).not_to include(error: :research_area_different_from_professors)
        end

        # O subform da matrícula valida cada linha contra as outras, e uma
        # delas pode ter vindo sem professor.
        it "should still check the area when another advisement of the enrollment has no professor" do
          advisement = @enrollment.advisements.build(professor: @out_of_area, main_advisor: true)
          @enrollment.advisements.build(main_advisor: false)
          expect(advisement).to have_error(:research_area_different_from_professors).on(:base)
        end
      end

      # O defeito de enrollment_has_authorized_advisor, nesta regra: relidas do
      # banco, as orientações traziam a em edição com o professor antigo, e
      # trocar pela tela de Orientações o único orientador da área por outro
      # professor passava sem erro.
      describe "when the only advisor in the research area is replaced" do
        before(:each) do
          @destroy_later << level = FactoryBot.create(:level)
          @destroy_later << @research_area = FactoryBot.create(:research_area)
          @destroy_later << in_area = FactoryBot.create(:professor)
          @destroy_later << FactoryBot.create(:professor_research_area, professor: in_area, research_area: @research_area)
          @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level, research_area: @research_area)
          [in_area, @other = FactoryBot.create(:professor)].each do |professor|
            @destroy_later << professor
            @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor, level: level)
          end
          @destroy_later << FactoryBot.create(:advisement, professor: in_area, enrollment: enrollment, main_advisor: true)
          @advisement = Advisement.find_by(enrollment: enrollment)
        end

        it "should have error when the new advisor is not in the research area" do
          @advisement.professor = @other
          expect(@advisement).to have_error(:research_area_different_from_professors).on(:base)
        end

        it "should not have error when the new advisor is in the research area" do
          @destroy_later << FactoryBot.create(:professor_research_area, professor: @other, research_area: @research_area)
          @advisement.professor = Professor.find(@other.id)
          expect(@advisement).to have(0).errors_on(:base)
        end
      end
    end
  end
  describe "Notification" do
    it "should send an email to the advisor when the advisement is created" do
      level = FactoryBot.create(:level)
      student = FactoryBot.create(:student, name: "Ana")
      enrollment = FactoryBot.create(:enrollment, level: level, student: student)
      professor = create_accredited_professor(level, email: "advisor@example.com")
      ActionMailer::Base.deliveries.clear

      FactoryBot.create(:advisement, professor: professor, enrollment: enrollment)

      expect(ActionMailer::Base.deliveries.map(&:to)).to eq([["advisor@example.com"]])
      email = ActionMailer::Base.deliveries.last
      expect(email.subject).to eq(I18n.t("notifications.advisement.email_to_advisor.subject"))
      expect(email.text_part.decoded).to include("Ana foi cadastrado como seu orientando")
    end
  end
  describe "Methods" do
    describe "to_label" do
      it "should return the expected string" do
        enrollment_number = "123"
        professor_name = "professor"
        advisement.enrollment = Enrollment.new(enrollment_number: enrollment_number)
        advisement.professor = Professor.new(name: professor_name)
        expect(advisement.to_label).to eql("#{enrollment_number} - #{professor_name}")
      end
      it "should show only what is filled in" do
        enrollment = Enrollment.new(enrollment_number: "123")
        professor = Professor.new(name: "professor")
        expect(Advisement.new(enrollment: enrollment).to_label).to eql("123")
        expect(Advisement.new(professor: professor).to_label).to eql("professor")
        expect(Advisement.new.to_label).to eql("")
      end
    end
    describe "co_advisor_list" do
      it "should return the expected string" do
        professor1_name = "Leonardo"
        professor2_name = "Vanessa"
        @destroy_later << professor0 = FactoryBot.create(:professor)
        @destroy_later << professor1 = FactoryBot.create(:professor, name: professor1_name)
        @destroy_later << professor2 = FactoryBot.create(:professor, name: professor2_name)
        @destroy_later << level = FactoryBot.create(:level)
        @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
        @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor0, level: level)
        @destroy_later << advisement = FactoryBot.create(:advisement, professor: professor0, enrollment: enrollment)
        advisement.enrollment.reload
        @destroy_later << FactoryBot.create(:advisement, professor: professor1, enrollment: advisement.enrollment, main_advisor: false)
        @destroy_later << FactoryBot.create(:advisement, professor: professor2, enrollment: advisement.enrollment, main_advisor: false)
        expect(advisement.co_advisor_list).to eql("#{professor1_name} , #{professor2_name}")
      end
    end
    describe "co_advisor_list among several advisements" do
      before(:each) do
        @level = FactoryBot.create(:level)
        @enrollment = FactoryBot.create(:enrollment, level: @level)
        # Id que não coincide com o da matrícula nem com o do professor.
        @main_professor = create_accredited_professor(@level, name: "Marta")
        @advisement = FactoryBot.create(:advisement, id: [@enrollment.id, @main_professor.id].max + 1,
                                                     professor: @main_professor, enrollment: @enrollment)
      end

      def add_co_advisor(name, enrollment)
        FactoryBot.create(:advisement, professor: create_accredited_professor(@level, name: name),
                                       enrollment: enrollment.reload, main_advisor: false)
      end

      it "should list the co-advisors by name, whatever the order of registration" do
        add_co_advisor("Vanessa", @enrollment)
        add_co_advisor("Leonardo", @enrollment)
        expect(@advisement.co_advisor_list).to eql("Leonardo , Vanessa")
      end

      it "should not list the co-advisors of other enrollments" do
        other_enrollment = FactoryBot.create(:enrollment, level: @level)
        FactoryBot.create(:advisement, professor: @main_professor, enrollment: other_enrollment)
        add_co_advisor("Vanessa", other_enrollment)
        expect(@advisement.co_advisor_list).to eql("")
      end

      it "should be empty while the enrollment or the professor is not chosen" do
        expect(Advisement.new(professor: @main_professor).co_advisor_list).to eql("")
        expect(Advisement.new(enrollment: @enrollment).co_advisor_list).to eql("")
      end
    end
    describe "without an enrollment" do
      it "should be neither active nor co-advised" do
        expect(Advisement.new.active).to be false
        expect(Advisement.new.co_advisor).to be false
      end
    end
    describe "active_order" do
      it "should tell apart the active advisement from the one of a dismissed enrollment" do
        level = FactoryBot.create(:level)
        advisement = FactoryBot.create(:advisement, professor: create_accredited_professor(level),
                                                    enrollment: FactoryBot.create(:enrollment, level: level))
        expect(advisement.active_order).to eq("true")
        FactoryBot.create(:dismissal, enrollment: advisement.enrollment)
        expect(advisement.active_order).to eq("false")
      end
    end
    describe "active" do
      context "should return true when " do
        it "the enrollment does not have a dismissal" do
          @destroy_later << level = FactoryBot.create(:level)
          @destroy_later << professor1 = FactoryBot.create(:professor)
          @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
          @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor1, level: level)
          @destroy_later << advisement = FactoryBot.create(:advisement, enrollment: enrollment, professor: professor1)
          expect(advisement.active).to be_truthy
        end
      end
      context "should return false when " do
        it "the enrollment have a dismissal" do
          @destroy_later << level = FactoryBot.create(:level)
          @destroy_later << professor1 = FactoryBot.create(:professor)
          @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
          @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor1, level: level)
          @destroy_later << advisement = FactoryBot.create(:advisement, enrollment: enrollment, professor: professor1)
          @destroy_later << FactoryBot.create(:dismissal, enrollment: enrollment)
          expect(advisement.active).to be_falsey
        end
      end
    end
    describe "co_advisor" do
      context "should return true when " do
        it "the enrollment have another advisement" do
          @destroy_later << level = FactoryBot.create(:level)
          @destroy_later << professor1 = FactoryBot.create(:professor)
          @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
          @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor1, level: level)
          @destroy_later << other_advisement = FactoryBot.create(:advisement, professor: professor1, enrollment: enrollment)
          other_advisement.enrollment.reload
          @destroy_later << FactoryBot.create(:advisement, enrollment: other_advisement.enrollment, main_advisor: false)
          expect(other_advisement.co_advisor).to be_truthy
        end
      end
      context "should return false when " do
        it "the enrollment does not have another advisement" do
          @destroy_later << level = FactoryBot.create(:level)
          @destroy_later << professor1 = FactoryBot.create(:professor)
          @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
          @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor1, level: level)
          @destroy_later << advisement = FactoryBot.create(:advisement, professor: professor1, enrollment: enrollment, main_advisor: true)
          expect(advisement.co_advisor).to be_falsey
        end
      end
    end
    describe "enrollment_has_advisors" do
      context "should return true when " do
        it "the enrollment have one advisement" do
          @destroy_later << level = FactoryBot.create(:level)
          @destroy_later << professor1 = FactoryBot.create(:professor)
          @destroy_later << enrollment = FactoryBot.create(:enrollment, level: level)
          @destroy_later << FactoryBot.create(:advisement_authorization, professor: professor1, level: level)
          @destroy_later << advisement = FactoryBot.create(:advisement, professor: professor1, enrollment: enrollment, main_advisor: true)
          expect(advisement.enrollment_has_advisors).to be_truthy
        end
      end
      context "should return false when " do
        it "the enrollment does not have any advisements" do
          @destroy_later << advisement.enrollment = FactoryBot.create(:enrollment)
          expect(advisement.enrollment_has_advisors).to be_falsey
        end
      end
    end
  end
end
