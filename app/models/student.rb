# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Represents a Student
class Student < ApplicationRecord
  include ::UserNameSyncConcern

  has_paper_trail

  MAX_PHOTO_SIZE_MB = 15

  mount_uploader :photo, ProfileUploader

  belongs_to :city, optional: true
  belongs_to :birth_city,
    optional: true,
    class_name: "City",
    foreign_key: "birth_city_id"
  belongs_to :birth_state,
    optional: true,
    class_name: "State",
    foreign_key: "birth_state_id"
  belongs_to :birth_country,
    optional: true,
    class_name: "Country",
    foreign_key: "birth_country_id"
  belongs_to :user, optional: true

  has_many :student_majors, dependent: :destroy
  has_many :majors, through: :student_majors

  has_many :enrollments, dependent: :restrict_with_exception
  has_many :admission_applications, dependent: :nullify,
    class_name: "Admissions::AdmissionApplication"

  validates :name, presence: true
  validates :cpf, presence: true, uniqueness: true
  validate :email_formats, if: :email_changed?
  validate :changed_to_different_user
  validate :photo_size_within_limit

  before_destroy :handle_user_role_removal

  accepts_nested_attributes_for :student_majors, allow_destroy: true

  before_save :set_birth_state_by_birth_city

  def has_user?
    return true unless self.user_id.nil?
    ! User.where(email: self.emails).empty?
  end

  def has_email?
    ! (self.email.nil? || self.email.empty?)
  end

  def emails
    return [] unless self.has_email?
    self.email.split(/[\s,;]/).filter { |email| email != "" }
  end

  def email_formats
    if emails.any? { |email| !URI::MailTo::EMAIL_REGEXP.match?(email) }
      errors.add(:email, :invalid)
    end
  end

  def first_email
    emails = self.emails
    return nil if emails.empty?
    emails[0]
  end

  def can_have_new_user?
    return false unless has_email?
    return false if has_user?
    true
  end

  def enrollments_number
    self.enrollments.collect { |enrollment|
      enrollment.enrollment_number
    }.join(", ")
  end

  def to_label
    "#{self.name}"
  end

  def birthplace
    return nil if birth_city.blank? && birth_state.blank?
    return "#{birth_state.country.name}" if birth_city.blank?
    "#{birth_city.state.country.name}"
  end

  def nationality
    if birth_country.present?
      return "#{birth_country.nationality}"
    elsif birth_state.present?
      return "#{birth_state.country.nationality}"
    elsif birth_city.present?
      return "#{birth_city.state.country.nationality}"
    end
    nil
  end

  def changed_to_different_user
    if (user_id_changed?) && (!user_id.blank?) && (!user_id_was.blank?)
      errors.add(:user, :changed_to_different_user)
    end
  end

  protected
    def set_birth_state_by_birth_city
      self.birth_state_id = birth_city.state_id unless birth_city.blank?
    end

  private
    def photo_size_within_limit
      # so o envio novo e medido, nao a foto que esta sendo removida
      return unless photo.present? && will_save_change_to_photo?
      return if remove_photo?
      if photo.file.size > MAX_PHOTO_SIZE_MB.megabytes
        errors.add(:photo, :file_too_large, count: MAX_PHOTO_SIZE_MB)
      end
    end
    def handle_user_role_removal
      return unless user.present?

      student_role = Role.find_by(id: Role::ROLE_ALUNO)
      if user.roles.include?(student_role)
        user.roles.delete(student_role)

        user.roles << Role.find_by(id: Role::ROLE_DESCONHECIDO) if user.roles.empty?

        if user.actual_role == Role::ROLE_ALUNO
          user.actual_role = user.user_max_role || Role::ROLE_DESCONHECIDO
        end

        user.save!
      end
    end
end
