# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

RSpec.describe Admissions::AdmissionProcess, type: :model do
  it { should be_able_to_be_destroyed }
  it { should have_many(:letter_requests).dependent(:delete_all) }
  it { should have_many(:evaluations).dependent(:destroy) }
  it { should have_many(:results).dependent(:destroy) }
  it { should have_many(:rankings).dependent(:destroy) }
  it { should have_many(:pendencies).dependent(:destroy) }

  it { should belong_to(:admission_process).required(true) }
  it { should belong_to(:filled_form).required(true) }
  it { should belong_to(:admission_phase).required(false) }
  it { should belong_to(:student).required(false) }
  it { should belong_to(:enrollment).required(false) }

  before(:all) do
    @admission_process = FactoryBot.create(:admission_process, :with_letter_template)
    @filled_form = FactoryBot.create(:filled_form)
    @destroy_later = []
  end
  after(:all) do
    @admission_process.delete
    @filled_form.delete
  end
  after(:each) do
    @destroy_later.each(&:delete)
    @destroy_later.clear
  end
  let(:admission_application) do
    @filled_form.is_filled = true
    Admissions::AdmissionApplication.new(
      name: "Ana",
      email: "ana@email.com",
      admission_process: @admission_process,
      filled_form: @filled_form
    )
  end
  subject { admission_application }
  describe "Validations" do
    it { should be_valid }
    it { should validate_presence_of(:name) }
    it { should validate_presence_of(:email) }
    # O limite e o da coluna: sem ele o banco recusa depois da validacao.
    it { should validate_length_of(:name).is_at_most(255) }
    it "accepts a name of 255 characters" do
      admission_application.name = "N" * 255

      expect(admission_application).not_to have_error(:too_long).on(:name)
    end

    it "rejects a name of 256 characters" do
      admission_application.name = "N" * 256

      admission_application.valid?

      expect(admission_application.errors.details[:name].pluck(:error)).to include(:too_long)
    end
    it "rejects an invalid new email" do
      admission_application.email = "not-an-email"

      expect(admission_application).to have_error(:invalid).on(:email)
    end

    it "accepts a valid new email" do
      admission_application.email = "ana@example.com"

      expect(admission_application).not_to have_error(:invalid).on(:email)
    end

    it "allows editing another attribute of an old invalid application" do
      admission_application.save!(validate: false)
      admission_application.name = "Ana Maria"

      expect(admission_application).to be_valid
    end

    it "rejects changing an old application to an invalid email" do
      admission_application.save!(validate: false)
      admission_application.email = "not-an-email"

      expect(admission_application).to have_error(:invalid).on(:email)
    end
    # Uniqueness of :email (scoped to admission_process, case- and accent-
    # insensitive) is covered in spec/models/uniqueness_spec.rb (neutral) and
    # spec/models/uniqueness_collation_spec.rb (MariaDB only).
    describe "number_of_letters_in_filled_form" do
      # A quantidade so e cobrada no envio pelo candidato e quando a lista de
      # cartas muda (letter_quantity_due?).
      before(:each) { admission_application.main_form_sent_by_candidate = true }

      context "should be valid when" do
        it "filled_form is blank" do
          admission_application.filled_form = nil
          @admission_process.min_letters = 1
          expect(admission_application).not_to have_error(:min_letters).with_parameters(count: 1).on :base
          @admission_process.max_letters = 1
          admission_application.letter_requests.build
          admission_application.letter_requests.build
          expect(admission_application).not_to have_error(:max_letters).with_parameters(count: 1).on :base
        end
        it "admission_process is blank" do
          admission_application.admission_process = nil
          @admission_process.min_letters = 1
          expect(admission_application).not_to have_error(:min_letters).with_parameters(count: 1).on :base
          @admission_process.max_letters = 1
          admission_application.admission_process = @admission_process
          admission_application.letter_requests.build
          admission_application.letter_requests.build
          admission_application.admission_process = nil
          expect(admission_application).not_to have_error(:max_letters).with_parameters(count: 1).on :base
        end
        it "admission_process has no letters" do
          admission_application.admission_process = nil
          @admission_process.max_letters = 0
          expect(admission_application).not_to have_error(:min_letters).with_parameters(count: 1).on :base
          expect(admission_application).not_to have_error(:max_letters).with_parameters(count: 1).on :base
        end
        it "filled_form is not filled" do
          admission_application.filled_form.is_filled = false
          @admission_process.min_letters = 1
          expect(admission_application).not_to have_error(:min_letters).with_parameters(count: 1).on :base
          @admission_process.max_letters = 1
          admission_application.letter_requests.build
          admission_application.letter_requests.build
          expect(admission_application).not_to have_error(:max_letters).with_parameters(count: 1).on :base
        end
      end
      context "should have error min_letters when" do
        it "filled_form is filled and min_letters is greater than 0" do
          @admission_process.min_letters = 1
          @admission_process.max_letters = nil
          expect(admission_application).to have_error(:min_letters).with_parameters(count: 1).on :base
        end
      end
      context "should have error max_letters when" do
        it "filled_form is filled and max_letters is greater than 0" do
          @admission_process.max_letters = 1
          admission_application.letter_requests.build
          admission_application.letter_requests.build
          expect(admission_application).to have_error(:max_letters).with_parameters(count: 1).on :base
        end
      end
      context "when the candidate is not sending the main form" do
        before(:each) do
          @admission_process.min_letters = 1
          @admission_process.max_letters = 1
          admission_application.main_form_sent_by_candidate = false
        end

        it "does not check the letters already saved" do
          expect(admission_application).not_to have_error(:min_letters).with_parameters(count: 1).on :base
        end
        it "checks when a letter is added" do
          2.times { admission_application.letter_requests.build }
          expect(admission_application).to have_error(:max_letters).with_parameters(count: 1).on :base
        end
        it "checks when a letter is removed, without counting it" do
          admission_application.save!
          FactoryBot.create(:letter_request, admission_application: admission_application)
          admission_application.letter_requests.reset
          admission_application.letter_requests.to_a.sole.mark_for_destruction
          expect(admission_application).to have_error(:min_letters).with_parameters(count: 1).on :base
        end
      end
      context "when assign_form receives a submission from the candidate" do
        before(:each) do
          admission_application.main_form_sent_by_candidate = nil
          @admission_process.min_letters = 1
          @admission_process.max_letters = nil
        end

        def submit
          admission_application.assign_form({}, check_candidate_permission: true)
          admission_application.errors.of_kind?(:base, :min_letters)
        end

        it "checks when the main form is open to the candidate" do
          expect(submit).to be true
        end
        it "does not check in a phase that keeps the main form, and the letters, closed" do
          admission_application.admission_phase = FactoryBot.create(:admission_phase, candidate_can_edit: false)
          expect(submit).to be false
        end
      end
    end
  end
  # Escopos, consolidação, cartas, condições e aluno correspondente:
  # admission_application_consolidation_spec.rb. Cópia para o aluno e envio de
  # formulários (update_student, assign_form):
  # admission_application_update_student_spec.rb.
  # ToDo: test before_save

  describe "Methods" do
    # ToDo: to_label
    # A data anterior entra na observacao da matricula por interpolacao, e era
    # formatada pelo monkey-patch global de Date#to_s (#625). A regiao estava
    # sem cobertura nenhuma quando o patch saiu.
    describe "update_enrollment" do
      let(:process) do
        FactoryBot.create(
          :admission_process, :with_letter_template,
          admission_date: Date.new(2021, 12, 31)
        )
      end
      let(:application) do
        Admissions::AdmissionApplication.new(
          name: "Ana", email: "ana@email.com", admission_process: process,
          filled_form: FactoryBot.create(:filled_form)
        )
      end
      let(:enrollment) do
        FactoryBot.create(:enrollment, admission_date: Date.new(2018, 3, 1))
      end

      it "logs the previous admission date in the brazilian format" do
        application.update_enrollment(enrollment)
        expect(enrollment.obs).to include("Valor anterior: 01/03/2018")
      end

      it "keeps the previous admission date out of the ISO format" do
        application.update_enrollment(enrollment)
        expect(enrollment.obs).not_to include("2018-03-01")
      end

      it "takes the admission date of the process" do
        application.update_enrollment(enrollment)
        expect(enrollment.admission_date).to eq Date.new(2021, 12, 1)
      end

      it "logs nothing when the date of the enrollment already matches" do
        enrollment.update!(admission_date: Date.new(2021, 12, 31))
        application.update_enrollment(enrollment)
        expect(enrollment.obs).to be_blank
      end
    end
    # A tela que volta sem gravar descarta o arquivo recebido em qualquer dos
    # formularios da candidatura que estao na memoria, e avisa se algum foi
    # descartado.
    describe "discard_unsaved_uploads" do
      before(:each) do
        template = create_admission_template("Inscricao", { "Curriculo" => Admissions::FormField::FILE })
        letter_template = create_admission_template(
          "Carta", { "Carta em PDF" => Admissions::FormField::FILE },
          template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
        )
        process = create_closed_admission_process(
          template, simple_url: "descarte-#{SecureRandom.hex(4)}", letter_template:
        )
        phase = add_phase(process, 1,
          candidate_form: create_admission_template("Documentos", { "Comprovante" => Admissions::FormField::FILE }),
          member_form: create_admission_template("Avaliacao", { "Planilha" => Admissions::FormField::FILE }))
        ranking = FactoryBot.create(:ranking_config, name: "Ranking #{SecureRandom.hex(3)}")
        FactoryBot.create(
          :form_field, form_template: ranking.form_template, name: "Anexo do ranking",
          field_type: Admissions::FormField::FILE, configuration: "{}"
        )
        FactoryBot.create(:admission_process_ranking, admission_process: process, ranking_config: ranking, order: 1)
        application = create_application(process, admission_phase: phase, fields: { "Curriculo" => "" })
        create_phase_result(application, phase, Admissions::AdmissionPhaseResult::CANDIDATE,
          filled: false, fields: { "Comprovante" => "" })
        create_evaluation(application, phase, professor_user("descarte-#{SecureRandom.hex(3)}@ic.uff.br"),
          fields: { "Planilha" => "" })
        letter = FactoryBot.create(
          :letter_request, admission_application: application,
          filled_form: FactoryBot.create(:filled_form, form_template: letter_template, is_filled: true)
        )
        fill_fields(letter.filled_form, { "Carta em PDF" => "" })
        ranking_result = Admissions::AdmissionRankingResult.create!(
          admission_application: application, ranking_config: ranking
        )
        fill_fields(ranking_result.filled_form, { "Anexo do ranking" => "" })
        @application = Admissions::AdmissionApplication.find(application.id)
      end

      def upload
        Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/user.png"), "image/png")
      end

      # Um campo de arquivo de cada formulario, na ordem em que a candidatura
      # os percorre, carregando as associacoes.
      def file_fields
        [
          @application.filled_form,
          *@application.letter_requests.map(&:filled_form),
          *@application.results.map(&:filled_form),
          *@application.evaluations.map(&:filled_form),
          *@application.rankings.map(&:filled_form),
        ].map do |filled_form|
          filled_form.fields.find { |field| field.form_field.field_type == Admissions::FormField::FILE }
        end
      end

      it "descarta o envio de todos os formularios, nao so o do primeiro" do
        fields = file_fields
        expect(fields.size).to eq(5)
        fields.each { |field| field.file = upload }

        expect(@application.discard_unsaved_uploads).to be(true)

        expect(fields.map(&:unsaved_upload?)).to eq([false] * 5)
      end

      it "devolve true quando so o ultimo formulario tem envio" do
        fields = file_fields
        fields.last.file = upload

        expect(@application.discard_unsaved_uploads).to be(true)
        expect(fields.last.unsaved_upload?).to be(false)
      end

      it "devolve false sem envio" do
        file_fields

        expect(@application.discard_unsaved_uploads).to be(false)
      end

      # O que nao foi carregado nao tem envio pendente, e nao e carregado.
      it "nao carrega a associacao que nao estava na memoria" do
        expect(@application.discard_unsaved_uploads).to be(false)
        expect(@application.association(:results)).not_to be_loaded
      end
    end
    # ToDo: phase_name
    # ToDo: identifier
    # ToDo: ordered_rankings
  end
end
