# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

RSpec.describe CustomVariable, type: :model do
  before(:all) do
    @destroy_later = []
  end
  after(:each) do
    @destroy_later.each(&:delete)
    @destroy_later.clear
  end

  let(:custom_variable) do
    CustomVariable.new(
      variable: "single_advisor_points"
    )
  end
  let(:default_from) { ActionMailer::Base.default[:from] }
  subject { custom_variable }
  describe "Validations" do
    it { should be_valid }
    it { should validate_presence_of(:variable) }

    context "max_upload_size_mb" do
      let(:max) { CustomVariable::MAX_UPLOAD_SIZE_MB }

      it "is invalid when value is zero" do
        cv = CustomVariable.new(variable: :max_upload_size_mb, value: "0")
        expect(cv).to have_error(:max_upload_size_mb_invalid).on(:value).with_parameters(max: max)
      end

      it "is invalid when value is negative" do
        cv = CustomVariable.new(variable: :max_upload_size_mb, value: "-5")
        expect(cv).to have_error(:max_upload_size_mb_invalid).on(:value).with_parameters(max: max)
      end

      it "is invalid when value is not a number" do
        cv = CustomVariable.new(variable: :max_upload_size_mb, value: "abc")
        expect(cv).to have_error(:max_upload_size_mb_invalid).on(:value).with_parameters(max: max)
      end

      it "is invalid when value exceeds the maximum" do
        cv = CustomVariable.new(variable: :max_upload_size_mb, value: (max + 1).to_s)
        expect(cv).to have_error(:max_upload_size_mb_invalid).on(:value).with_parameters(max: max)
      end

      it "is valid when value is the maximum" do
        cv = CustomVariable.new(variable: :max_upload_size_mb, value: max.to_s)
        expect(cv).to be_valid
      end

      it "is valid when value is within range" do
        cv = CustomVariable.new(variable: :max_upload_size_mb, value: "10")
        expect(cv).to be_valid
      end

      it "is valid when value has surrounding whitespace" do
        cv = CustomVariable.new(variable: :max_upload_size_mb, value: " 10 ")
        expect(cv).to be_valid
      end
    end

    # Toda variavel e lida por find_by_variable, que devolve uma linha so e sem
    # ordem garantida: com duas, a tela mostra um valor e o sistema usa outro.
    context "uniqueness" do
      before(:each) do
        CustomVariable.create!(variable: :instance_name, value: "Programa A")
      end

      it "refuses a second row of any variable" do
        duplicate = CustomVariable.new(variable: :instance_name, value: "Programa B")

        expect(duplicate).to have_error(:check_duplicate).on(:base).with_parameters(variable: "instance_name")
      end

      it "refuses renaming another row to a variable that exists" do
        other = CustomVariable.create!(variable: :reply_to, value: "secretaria@example.com")
        other.variable = "instance_name"

        expect(other).to have_error(:check_duplicate).on(:base).with_parameters(variable: "instance_name")
      end

      # Controle: a propria linha nao conta como repetida ao ser editada.
      it "accepts editing the value of the existing row" do
        existing = CustomVariable.find_by_variable(:instance_name)
        existing.value = "Programa C"

        expect(existing).to be_valid
      end

      # Instalacao que ja tinha a variavel repetida antes desta validacao: a
      # repeticao trava a edicao de qualquer das linhas, com mensagem que diz
      # como sair dela (excluir a outra). Um exemplo por combinacao de gravacao
      # (nova ou edicao), nome (trocado ou igual) e outra linha com o mesmo
      # nome: "instance_name" esta repetida, "reply_to" esta numa linha so e
      # "quadrennial_period" nao existe.
      context "when the variable is already duplicated" do
        before(:each) do
          CustomVariable.new(variable: :instance_name, value: "Programa B").save!(validate: false)
          CustomVariable.create!(variable: :reply_to, value: "secretaria@example.com")
        end

        def duplicated_row
          CustomVariable.where(variable: :instance_name).order(:id).first
        end

        def single_row
          CustomVariable.find_by_variable(:reply_to)
        end

        [
          ["linha 1: nova, sem outra linha com o nome, e aceita",
            -> { CustomVariable.new(variable: :quadrennial_period, value: "2025-2028") }, nil],
          ["linha 2: nova, com outra linha com o nome, e recusada",
            -> { CustomVariable.new(variable: :instance_name, value: "Programa D") }, :check_duplicate],
          ["linha 3: edicao que troca para nome sem outra linha e aceita",
            -> { duplicated_row.tap { |row| row.variable = "quadrennial_period" } }, nil],
          ["linha 4: edicao que troca para nome de outra linha e recusada",
            -> { single_row.tap { |row| row.variable = "instance_name" } }, :check_duplicate],
          ["linha 5: edicao sem trocar o nome, sem outra linha, e aceita",
            -> { single_row.tap { |row| row.value = "outra@example.com" } }, nil],
          ["linha 6: edicao sem trocar o nome da variavel ja repetida e recusada",
            -> { duplicated_row.tap { |row| row.value = "Programa C" } }, :check_duplicate_existing],
        ].each do |description, build, error|
          it description do
            record = instance_exec(&build)

            if error
              variable = record.variable.to_s
              expect(record).to have_error(error).on(:base).with_parameters(variable:)
            else
              expect(record).to be_valid
            end
          end
        end

        it "accepts deleting one of the rows, and then editing the other" do
          expect(duplicated_row.destroy).to be_truthy

          remaining = duplicated_row
          remaining.value = "Programa C"
          expect(remaining).to be_valid
          expect(CustomVariable.where(variable: :instance_name).count).to eq(1)
        end
      end
    end
  end

  describe "Methods" do
    context "single_advisor_points" do
      it "should return 1.0 when there is no variable defined" do
        config = CustomVariable.find_by_variable(:single_advisor_points)
        config.delete unless config.nil?

        expect(CustomVariable.single_advisor_points).to eq(1.0)
      end

      it "should return 2.0 when it is defined to 2.0" do
        config = CustomVariable.find_by_variable(:single_advisor_points)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create(variable: :single_advisor_points, value: "2.0")

        expect(CustomVariable.single_advisor_points).to eq(2.0)
      end
    end

    context "multiple_advisor_points" do
      it "should return 0.5 when there is no variable defined" do
        config = CustomVariable.find_by_variable(:multiple_advisor_points)
        config.delete unless config.nil?

        expect(CustomVariable.multiple_advisor_points).to eq(0.5)
      end

      it "should return 2.0 when it is defined to 2.0" do
        config = CustomVariable.find_by_variable(:multiple_advisor_points)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create(variable: :multiple_advisor_points, value: "2.0")

        expect(CustomVariable.multiple_advisor_points).to eq(2.0)
      end
    end

    context "identity_issuing_country" do
      it "should return '' when there is no variable defined" do
        config = CustomVariable.find_by_variable(:identity_issuing_country)
        config.delete unless config.nil?

        expect(CustomVariable.identity_issuing_country).to eq("")
      end

      it "should return 'Brasil' when it is defined to bla" do
        config = CustomVariable.find_by_variable(:identity_issuing_country)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create(variable: :identity_issuing_country, value: "Brasil")

        expect(CustomVariable.identity_issuing_country).to eq("Brasil")
      end
    end

    context "class_schedule_text" do
      it "should return '' when there is no variable defined" do
        config = CustomVariable.find_by_variable(:class_schedule_text)
        config.delete unless config.nil?

        expect(CustomVariable.class_schedule_text).to eq("")
      end

      it "should return 'bla' when it is defined to bla" do
        config = CustomVariable.find_by_variable(:class_schedule_text)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create(variable: :class_schedule_text, value: "bla")

        expect(CustomVariable.class_schedule_text).to eq("bla")
      end
    end

    context "redirect_email" do
      it "should return nil when there is no variable defined" do
        config = CustomVariable.find_by_variable(:redirect_email)
        config.delete unless config.nil?

        expect(CustomVariable.redirect_email).to eq(nil)
      end

      it "should return '' when the value is nil" do
        config = CustomVariable.find_by_variable(:redirect_email)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create(variable: :redirect_email, value: nil)

        expect(CustomVariable.redirect_email).to eq("")
      end

      it "should return 'bla' when it is defined to bla" do
        config = CustomVariable.find_by_variable(:redirect_email)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create(variable: :redirect_email, value: "bla")

        expect(CustomVariable.redirect_email).to eq("bla")
      end
    end

    context "reply_to" do
      it "should return default value when there is no variable defined" do
        config = CustomVariable.find_by_variable(:reply_to)
        config.delete unless config.nil?

        expect(CustomVariable.reply_to).to eq(default_from)
      end

      it "should return default value when the value is nil" do
        config = CustomVariable.find_by_variable(:reply_to)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create(variable: :reply_to, value: nil)

        expect(CustomVariable.reply_to).to eq(default_from)
      end

      it "should return value when the values is defined" do
        config = CustomVariable.find_by_variable(:reply_to)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create(variable: :reply_to, value: "email@email.com.br")

        expect(CustomVariable.reply_to).to eq("email@email.com.br")
      end
    end

    context "notification_footer" do
      it "should return '' when there is no variable defined" do
        config = CustomVariable.find_by_variable(:notification_footer)
        config.delete unless config.nil?

        expect(CustomVariable.notification_footer).to eq("")
      end

      it "should return 'bla' when it is defined to bla" do
        config = CustomVariable.find_by_variable(:notification_footer)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create(variable: :notification_footer, value: "bla")

        expect(CustomVariable.notification_footer).to eq("bla")
      end
    end

    context "instance_name" do
      it "should return nil when there is no variable defined" do
        config = CustomVariable.find_by_variable(:instance_name)
        config.delete unless config.nil?

        expect(CustomVariable.instance_name).to eq(nil)
      end

      it "should return 'Computacao' when it is defined to Computacao" do
        config = CustomVariable.find_by_variable(:instance_name)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create(variable: :instance_name, value: "Computacao")

        expect(CustomVariable.instance_name).to eq("Computacao")
      end
    end

    context "minimum grade for approval" do
      it "should return 60 when there is no variable defined" do
        config = CustomVariable.find_by_variable(:minimum_grade_for_approval)
        config.delete unless config.nil?

        expect(CustomVariable.minimum_grade_for_approval).to eq(60)
      end

      it "should return 60 when the value is blank" do
        config = CustomVariable.find_by_variable(:minimum_grade_for_approval)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :minimum_grade_for_approval, value: "")

        expect(CustomVariable.minimum_grade_for_approval).to eq(60)
      end

      it "should return 70 when it is defined to 7.0" do
        config = CustomVariable.find_by_variable(:minimum_grade_for_approval)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :minimum_grade_for_approval, value: "7.0")

        expect(CustomVariable.minimum_grade_for_approval).to eq(70)
      end
    end

    context "grade of disapproval for absence" do
      it "should return nil when there is no variable defined" do
        config = CustomVariable.find_by_variable(:grade_of_disapproval_for_absence)
        config.delete unless config.nil?

        expect(CustomVariable.grade_of_disapproval_for_absence).to eq(nil)
      end

      it "should return nil when the value is blank" do
        config = CustomVariable.find_by_variable(:grade_of_disapproval_for_absence)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :grade_of_disapproval_for_absence, value: "")

        expect(CustomVariable.grade_of_disapproval_for_absence).to eq(nil)
      end

      it "should return 50 when it is defined to 5.0" do
        config = CustomVariable.find_by_variable(:grade_of_disapproval_for_absence)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :grade_of_disapproval_for_absence, value: "5.0")

        expect(CustomVariable.grade_of_disapproval_for_absence).to eq(50)
      end
    end

    context "professor login can post grades" do
      it "should return 'no' when there is no variable defined" do
        config = CustomVariable.find_by_variable(:professor_login_can_post_grades)
        config.delete unless config.nil?

        expect(CustomVariable.professor_login_can_post_grades).to eq("no")
      end

      it "should return 'no' when value is nil" do
        config = CustomVariable.find_by_variable(:professor_login_can_post_grades)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :professor_login_can_post_grades, value: nil)

        expect(CustomVariable.professor_login_can_post_grades).to eq("no")
      end

      it "should return 'yes' when it is defined to yes" do
        config = CustomVariable.find_by_variable(:professor_login_can_post_grades)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :professor_login_can_post_grades, value: "yes")

        expect(CustomVariable.professor_login_can_post_grades).to eq("yes")
      end

      it "should return 'yes_all_semesters' when it is defined to yes_all_semesters" do
        config = CustomVariable.find_by_variable(:professor_login_can_post_grades)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :professor_login_can_post_grades, value: "yes_all_semesters")

        expect(CustomVariable.professor_login_can_post_grades).to eq("yes_all_semesters")
      end
    end

    context "month year range" do
      it "should return default [20, 10, false] when there is no variable defined" do
        config = CustomVariable.find_by_variable(:month_year_range)
        config.delete unless config.nil?

        expect(CustomVariable.month_year_range).to eq([20, 10, false])
      end

      it "should return [5, 5, false] when it is defined to '5:5'" do
        config = CustomVariable.find_by_variable(:month_year_range)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :month_year_range, value: "5:5")

        expect(CustomVariable.month_year_range).to eq([5, 5, false])
      end

      it "should return [3, 3, true] when it is defined to '~3'" do
        config = CustomVariable.find_by_variable(:month_year_range)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :month_year_range, value: "~3")

        expect(CustomVariable.month_year_range).to eq([3, 3, true])
      end
    end

    context "year semester range" do
      it "should return default [20, 1, true] when there is no variable defined" do
        config = CustomVariable.find_by_variable(:year_semester_range)
        config.delete unless config.nil?

        expect(CustomVariable.year_semester_range).to eq([20, 1, true])
      end

      it "should return [10, 5, false] when it is defined to '10:5'" do
        config = CustomVariable.find_by_variable(:year_semester_range)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :year_semester_range, value: "10:5")

        expect(CustomVariable.year_semester_range).to eq([10, 5, false])
      end
    end

    context "past calendar range" do
      it "should return default hash when there is no variable defined" do
        config = CustomVariable.find_by_variable(:past_calendar_range)
        config.delete unless config.nil?

        result = CustomVariable.past_calendar_range
        expect(result).to be_a(Hash)
        expect(result).to have_key("minDate")
        expect(result).to have_key("maxDate")
      end

      it "should return a hash with minDate and maxDate when defined" do
        config = CustomVariable.find_by_variable(:past_calendar_range)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :past_calendar_range, value: "5:2")

        result = CustomVariable.past_calendar_range
        expect(result["minDate"]).to eq("-5Y")
        expect(result["maxDate"]).to eq("+2Y")
      end
    end

    context "academic calendar range" do
      it "should return default hash when there is no variable defined" do
        config = CustomVariable.find_by_variable(:academic_calendar_range)
        config.delete unless config.nil?

        result = CustomVariable.academic_calendar_range
        expect(result).to be_a(Hash)
        expect(result).to have_key("minDate")
        expect(result).to have_key("maxDate")
      end

      it "should return a hash with minDate and maxDate when defined" do
        config = CustomVariable.find_by_variable(:academic_calendar_range)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :academic_calendar_range, value: "3:1")

        result = CustomVariable.academic_calendar_range
        expect(result["minDate"]).to eq("-3Y")
        expect(result["maxDate"]).to eq("+1Y")
      end
    end

    context "quadrennial period" do
      it "should return 'Not defined' when there is no variable defined" do
        config = CustomVariable.find_by_variable(:quadrennial_period)
        config.delete unless config.nil?

        expect(CustomVariable.quadrennial_period).to eq("Not defined")
      end

      it "should return '2021-2024' when it is defined to 2021-2024" do
        config = CustomVariable.find_by_variable(:quadrennial_period)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :quadrennial_period, value: "2021-2024")

        expect(CustomVariable.quadrennial_period).to eq("2021-2024")
      end
    end

    context "enable advisor accreditation validation" do
      it "should return true when there is no variable defined" do
        config = CustomVariable.find_by_variable(:enable_advisor_accreditation_validation)
        config.delete unless config.nil?

        expect(CustomVariable.enable_advisor_accreditation_validation).to eq(true)
      end

      it "should return true when the value is blank" do
        config = CustomVariable.find_by_variable(:enable_advisor_accreditation_validation)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :enable_advisor_accreditation_validation, value: "")

        expect(CustomVariable.enable_advisor_accreditation_validation).to eq(true)
      end

      it "should return true when it is defined to yes" do
        config = CustomVariable.find_by_variable(:enable_advisor_accreditation_validation)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :enable_advisor_accreditation_validation, value: "yes")

        expect(CustomVariable.enable_advisor_accreditation_validation).to eq(true)
      end

      it "should return false when it is defined to no" do
        config = CustomVariable.find_by_variable(:enable_advisor_accreditation_validation)
        config.delete unless config.nil?
        @destroy_later << CustomVariable.create!(variable: :enable_advisor_accreditation_validation, value: "no")

        expect(CustomVariable.enable_advisor_accreditation_validation).to eq(false)
      end
    end
    context "max upload size mb" do
      it "should return 15 when there is no variable defined" do
        expect(CustomVariable.max_upload_size_mb).to eq(15)
      end

      it "should return 15 when the value is blank" do
        @destroy_later << CustomVariable.create!(variable: :max_upload_size_mb, value: "")

        expect(CustomVariable.max_upload_size_mb).to eq(15)
      end

      it "should return 10 when it is defined to 10" do
        @destroy_later << CustomVariable.create!(variable: :max_upload_size_mb, value: "10")

        expect(CustomVariable.max_upload_size_mb).to eq(10)
      end

      it "should ignore surrounding whitespace" do
        @destroy_later << CustomVariable.create!(variable: :max_upload_size_mb, value: " 10 ")

        expect(CustomVariable.max_upload_size_mb).to eq(10)
      end

      it "should return the maximum allowed when it is defined to it" do
        max = CustomVariable::MAX_UPLOAD_SIZE_MB
        @destroy_later << CustomVariable.create!(variable: :max_upload_size_mb, value: max.to_s)

        expect(CustomVariable.max_upload_size_mb).to eq(max)
      end

      it "should fall back to 15 when a stored value is invalid" do
        # Linha gravada sem passar pelo validador (console, rake, paper_trail)
        cv = CustomVariable.new(variable: :max_upload_size_mb, value: "abc")
        cv.save!(validate: false)
        @destroy_later << cv

        expect(CustomVariable.max_upload_size_mb).to eq(15)
      end
    end
  end
end
