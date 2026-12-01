# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

module PersonNameHelper
  LOWERCASE_PARTICLES = %w[
    de da do das dos e di du del van von der la le
  ].freeze

  ROMAN_SUFFIXES = %w[II III IV].freeze

  WORD_PART_SEPARATORS = /([-'’])/

  module_function

  def all_caps_name?(name)
    return false unless name.is_a?(String)
    name.match?(/\p{L}/) && !name.match?(/\p{Ll}/)
  end

  def normalize_name_case(name)
    return name unless all_caps_name?(name)

    position = 0
    name.split(/(\s+)/).map do |token|
      next token if token.match?(/\A\s+\z/)
      normalized = normalize_word(token, first: position.zero?)
      position += 1
      normalized
    end.join
  end

  def normalize_word(word, first:)
    lower = word.downcase
    return lower if !first && LOWERCASE_PARTICLES.include?(lower)
    return word if ROMAN_SUFFIXES.include?(word)

    word.split(WORD_PART_SEPARATORS).map do |part|
      part.match?(WORD_PART_SEPARATORS) ? part : part.capitalize
    end.join
  end
end
