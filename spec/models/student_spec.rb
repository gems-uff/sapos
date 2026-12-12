# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

RSpec.describe Student, type: :model do
  it { should be_able_to_be_destroyed }
  it { should have_many(:student_majors).dependent(:destroy) }
  it { should have_many(:majors).through(:student_majors) }
  it { should have_many(:enrollments).dependent(:restrict_with_exception) }

  before(:all) do
    @destroy_later = []
    @role_aluno = FactoryBot.create :role_aluno
    @role = FactoryBot.create(:role)
  end
  after(:each) do
    @destroy_later.each(&:delete)
    @destroy_later.clear
  end
  after(:all) do
    @role_aluno.delete
    @role.delete
  end
  let(:student) do
    Student.new(
      name: "Ana",
      cpf: "a123.456.789-10"
    )
  end
  subject { student }
  describe "Validations" do
    it { should be_valid }
    it { should belong_to(:city).required(false) }
    it { should belong_to(:birth_city).required(false) }
    it { should belong_to(:birth_state).required(false) }
    it { should belong_to(:birth_country).required(false) }
    it { should belong_to(:user).required(false) }
    it { should validate_presence_of(:name) }
    it { should validate_presence_of(:cpf) }

    it "rejects an invalid email" do
      student.email = "banshee wf.com"

      expect(student).to have_error(:invalid).on(:email)
    end

    it "accepts multiple valid emails" do
      student.email = "ana@example.com, bia@example.com"

      expect(student).not_to have_error(:invalid).on(:email)
    end

    it "allows editing another attribute of an old invalid student" do
      student.email = "banshee wf.com"
      student.save!(validate: false)
      student.name = "Ana Maria"

      expect(student).to be_valid
    end

    describe "user" do
      context "should be valid when" do
        it "user is set to null after a predefined value" do
          @destroy_later << user1 = FactoryBot.create(:user, email: "abc@def.com", actual_role: Role::ROLE_ALUNO)
          student.user = user1
          student.save(validate: false)
          @destroy_later << student
          student.user = nil
          expect(student).to have(0).errors_on :user
        end
      end
      context "should have error changed_to_different_user when" do
        it "user is set to a different user" do
          @destroy_later << user1 = FactoryBot.create(:user, email: "abc@def.com", actual_role: Role::ROLE_ALUNO)
          @destroy_later << user2 = FactoryBot.create(:user, email: "def@ghi.com", actual_role: Role::ROLE_ALUNO)
          student.user = user1
          student.save(validate: false)
          @destroy_later << student
          student.user = user2
          expect(student).to have_error(:changed_to_different_user).on :user
        end
      end
    end

    describe "photo" do
      before(:each) do
        student.photo = Rack::Test::UploadedFile.new(
          Rails.root.join("spec/fixtures/user.png"), "image/png"
        )
      end

      def stub_photo_size(bytes)
        allow(student.photo).to receive(:file).and_return(double(size: bytes))
      end

      it "is valid when the photo is within the limit" do
        stub_photo_size(14.megabytes)
        expect(student).to be_valid
      end

      it "is invalid when the photo exceeds the limit" do
        stub_photo_size(16.megabytes)
        expect(student).to have_error(:file_too_large).on(:photo).with_parameters(count: 15)
      end

      context "when the stored photo is above the limit" do
        # A foto nao tinha limite antes, e a coluna guarda ate 16 MiB: pode
        # haver foto gravada acima de 15 MB. O tamanho gravado e o da linha em
        # carrier_wave_files, que se infla aqui para nao gravar 16 MB.
        let(:stored) do
          student.save!
          CarrierWave::Storage::ActiveRecord::ActiveRecordFile
            .find_by(medium_hash: student.photo_identifier)
            .update_column(:size, 16.megabytes)
          Student.find(student.id)
        end

        it "does not measure the stored photo again" do
          expect(stored).to be_valid
        end

        it "lets the photo be removed" do
          stored.remove_photo = "1"

          expect(stored).to be_valid
          # Remover so desliga o arquivo do registro: a linha fica.
          expect { stored.save! }.not_to change(CarrierWave::Storage::ActiveRecord::ActiveRecordFile, :count)
          expect(Student.find(stored.id).photo).to be_blank
        end
      end
    end
  end
  describe "Methods" do
    describe "emails" do
      it "should return an empty list when no email is stored" do
        student.email = ""
        expect(student.emails).to eq([])
      end

      it "should return a list with one email when a single one is stored" do
        student.email = "abc@def.com"
        expect(student.emails).to eq(["abc@def.com"])
      end

      it "should return a list of emails when multiple are stored" do
        student.email = "abc@def.com def@ghi.com, ghi@jkl.com;jkl@mno.com"
        expect(student.emails).to eq(["abc@def.com", "def@ghi.com", "ghi@jkl.com", "jkl@mno.com"])
      end
    end

    describe "first_email" do
      it "should return nil when no email is stored" do
        student.email = ""
        expect(student.first_email).to eq(nil)
      end

      it "should return the email when a single one is stored" do
        student.email = "abc@def.com"
        expect(student.first_email).to eq("abc@def.com")
      end

      it "should return the first email when multiple are stored" do
        student.email = "abc@def.com def@ghi.com, ghi@jkl.com;jkl@mno.com"
        expect(student.first_email).to eq("abc@def.com")
      end
    end

    describe "can_have_new_user?" do
      it "should return true if the student has an active enrollment that allows users and has no associated user" do
        student.email = "abc@def.com"
        expect(student.can_have_new_user?).to eq(true)
      end
      it "should return false if the student has the same email as an user" do
        @destroy_later << FactoryBot.create(:user, :student, email: "abc@def.com")
        student.email = "abc@def.com"
        expect(student.can_have_new_user?).to eq(false)
      end
      it "should return false if the student has the same email as an user among a list of emails" do
        @destroy_later << FactoryBot.create(:user, :student, email: "def@ghi.com")
        student.email = "abc@def.com;def@ghi.com"
        expect(student.can_have_new_user?).to eq(false)
      end
      it "should return false if the student already has an user" do
        student.email = "abc@def.com"
        @destroy_later << student.user = FactoryBot.create(:user, :student, email: "def@ghi.com")
        expect(student.can_have_new_user?).to eq(false)
      end
    end

    describe "enrollments_number" do
      it "should return the enrollment number when the student has one enrollment" do
        @destroy_later << FactoryBot.create(:enrollment, enrollment_number: "M123", student: student)
        expect(student.enrollments_number).to eq("M123")
      end

      it "should return the enrollments number separated by comma when the student has two enrollments" do
        @destroy_later << FactoryBot.create(:enrollment, enrollment_number: "M123", student: student)
        @destroy_later << FactoryBot.create(:enrollment, enrollment_number: "D234", student: student)
        expect(student.enrollments_number).to eq("M123, D234")
      end
    end

    describe "birthplace" do
      it "should return country, when birth_city is specified" do
        city = FactoryBot.build(:city)
        student.birth_city = city
        expect(student.birthplace).to eq("#{city.state.country.name}")
      end
      it "should return country, when birth_city is not specified" do
        state = FactoryBot.build(:state)
        student.birth_state = state
        expect(student.birthplace).to eq("#{state.country.name}")
      end
      it "should return nil when neither birth_city and birth_state are specified" do
        expect(student.birthplace).to be_nil
      end
    end
  end
  describe "Before save" do
    it "should set the birth_state when birth_city is filled" do
      @destroy_later << birth_city = FactoryBot.create(:city)
      @destroy_later << birth_state = FactoryBot.create(:state)
      student.birth_state = birth_state
      student.birth_city = nil
      student.birth_city = birth_city
      expect(student.birth_state).to eq(birth_state)

      student.save
      @destroy_later << student
      expect(student.birth_state).to eq(birth_city.state)
      expect(student.birth_state).not_to eq(birth_state)
    end

    it "should not set the birth_state when birth_city is not filled" do
      @destroy_later << birth_state = FactoryBot.create(:state)
      student.birth_state = birth_state
      student.birth_city = nil
      expect(student.birth_state).to eq(birth_state)
      student.save
      @destroy_later << student
      expect(student.birth_state).to eq(birth_state)
    end
  end

  describe "Before destroy" do
    it "should assign unknown role when user has only student role" do
      @destroy_later << FactoryBot.create(:role_desconhecido)
      @destroy_later << user = FactoryBot.create(:user, actual_role: Role::ROLE_ALUNO)
      @destroy_later << student = FactoryBot.create(:student, user: user)
      user.roles << @role_aluno
      user.save!

      student.destroy
      user.reload

      expect(user.roles.count).to eq(1)
      expect(user.roles).not_to include(@role_aluno)
      expect(user.roles.first.id).to eq(Role::ROLE_DESCONHECIDO)
      expect(user.actual_role).to eq(Role::ROLE_DESCONHECIDO)
    end

    it "should keep other roles when user has multiple roles" do
      @destroy_later << admin_role = FactoryBot.create(:role_administrador)
      @destroy_later << user = FactoryBot.create(:user, actual_role: Role::ROLE_ADMINISTRADOR)
      @destroy_later << student = FactoryBot.create(:student, user: user)
      user.roles << @role_aluno
      user.roles << admin_role
      user.save!

      student.destroy
      user.reload

      expect(user.roles.count).to eq(1)
      expect(user.roles).to include(admin_role)
      expect(user.roles).not_to include(@role_aluno)
      expect(user.actual_role).to eq(Role::ROLE_ADMINISTRADOR)
    end
  end

  describe "After save" do
    it "should propagate a name change to the associated user" do
      @destroy_later << user = FactoryBot.create(:user, :student, name: "JOAO CARLOS DOS SANTOS", email: "abc@def.com")
      student.email = "abc@def.com"
      student.user = user
      student.save(validate: false)
      @destroy_later << student

      student.update(name: "Joao Carlos dos Santos")

      expect(user.reload.name).to eq("Joao Carlos dos Santos")
    end

    it "should not raise when the student has no associated user" do
      student.save!
      @destroy_later << student

      expect { student.update(name: "Joao Carlos dos Santos") }.not_to raise_error
    end

    it "should propagate the name when an existing user is linked to the student" do
      @destroy_later << user = FactoryBot.create(
        :user, :student, name: "NOME VELHO DO USUARIO", email: "abc@def.com"
      )
      student.email = "abc@def.com"
      student.save(validate: false)
      @destroy_later << student

      student.update(user: user)

      expect(user.reload.name).to eq("Ana")
    end

    it "should not touch the user when a different attribute changes" do
      @destroy_later << user = FactoryBot.create(:user, :student, name: "Ana", email: "abc@def.com")
      student.email = "abc@def.com"
      student.user = user
      student.save(validate: false)
      @destroy_later << student

      expect(user).not_to receive(:save)
      expect(student.update(cpf: "b123.456.789-10")).to be true
    end

    # As validacoes de User nao olham o nome: elas reprovam o registro por papel
    # e por associacao. Se a propagacao as respeitasse, o nome do usuario ficaria
    # parado justamente nos casos que a #657 quer consertar.
    it "should propagate the name even when the user fails its own validations" do
      @destroy_later << role_professor = FactoryBot.create(:role_professor)
      @destroy_later << user = FactoryBot.create(:user, :student, name: "Ana", email: "abc@def.com")
      @destroy_later << FactoryBot.create(:user_role, user: user, role: role_professor)
      student.email = "abc@def.com"
      student.user = user
      student.save(validate: false)
      @destroy_later << student

      # Controle: o usuario esta mesmo invalido -- tem papel de professor e nao
      # tem registro de professor. Sem esta linha, o verde abaixo tambem seria
      # compativel com uma validacao que simplesmente deixou de existir.
      expect(user.reload).not_to be_valid

      student.update(name: "Joao Carlos dos Santos")

      expect(user.reload.name).to eq("Joao Carlos dos Santos")
    end
  end
end
