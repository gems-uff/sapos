# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class Admissions::StudentMatcher
  def self.cpf_key(value)
    value.to_s.gsub(/[\s.-]/, "")
  end

  def self.email_keys(value)
    value.to_s.split(/[\s,;]/).reject(&:empty?).map(&:downcase)
  end

  def initialize(rows = Student.pluck(:id, :cpf, :email))
    @ids_by_cpf = {}
    @ids_by_email = {}
    rows.each do |id, cpf, email|
      key = self.class.cpf_key(cpf)
      (@ids_by_cpf[key] ||= []) << id unless key.empty?
      self.class.email_keys(email).each do |address|
        (@ids_by_email[address] ||= []) << id
      end
    end
  end

  def ids_by_cpf(cpf)
    key = self.class.cpf_key(cpf)
    key.empty? ? [] : @ids_by_cpf.fetch(key, [])
  end

  def ids_by_email(email)
    @ids_by_email.fetch(email.to_s.strip.downcase, [])
  end
end
