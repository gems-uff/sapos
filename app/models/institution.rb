# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Represents an institution
class Institution < ApplicationRecord
  has_paper_trail

  # O curso muda de instituição no cadastro dele; tirá-lo daqui é recusado. Sem
  # o callback, o writer da associação anularia institution_id, que é obrigatório.
  has_many :majors, dependent: :restrict_with_exception,
    before_remove: :keep_removed_major
  has_many :affiliations
  has_many :professors, through: :affiliations


  validates :name, presence: true, uniqueness: true
  validate :majors_not_removed

  def to_label
    "#{self.name}"
  end

  def self.search_name(institution: nil, substring: false)
    institution = "%#{institution}%" if institution.present? && substring
    Institution.where(
      "name LIKE :institution
       OR code LIKE :institution
      ", { institution: institution }
    )
  end

  private
    # O abort cancela a retirada de todos os cursos do envio, no primeiro, e
    # eles continuam na associação: o formulário recusado volta com eles.
    def keep_removed_major(major)
      return unless major.persisted?

      @kept_major = major
      throw :abort
    end

    def majors_not_removed
      errors.add(:base, :major_removal_not_allowed, major: @kept_major.name) if @kept_major
    end
end
