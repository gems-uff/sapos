# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class PluralizeCourseClassProfessorEmailTemplateFields < ActiveRecord::Migration[7.0]
  TEMPLATE_FIELDS = %w[to subject body].freeze

  def rewrite(text, direct_course_class, direction)
    return text if text.nil?

    if direction == :up
      if direct_course_class
        text.gsub(/professor\s*\.\s*email\b/, "professors_emails")
          .gsub(/professor\s*\.\s*name\b/, "professors_names")
      else
        text.gsub(
          /course_class\s*\.\s*professor\s*\.\s*email\b/,
          "course_class.professors_emails"
        ).gsub(
          /course_class\s*\.\s*professor\s*\.\s*name\b/,
          "course_class.professors_names"
        )
      end
    elsif direct_course_class
      text.gsub(/professors_emails\b/, "professor.email")
        .gsub(/professors_names\b/, "professor.name")
    else
      text.gsub(
        /course_class\s*\.\s*professors_emails\b/,
        "course_class.professor.email"
      ).gsub(
        /course_class\s*\.\s*professors_names\b/,
        "course_class.professor.name"
      )
    end
  end

  def unresolved_reference?(text, direct_course_class)
    return false if text.nil?

    pattern = if direct_course_class
      /professor\s*(?:\.|&\.)\s*(?:email|name)\b/
    else
      /course_class\s*\.\s*professor\s*(?:\.|&\.)\s*(?:email|name)\b/
    end
    text.match?(pattern)
  end

  def migrate_templates(direction)
    EmailTemplate.disable_erb_validation! do
      EmailTemplate.find_each do |template|
        direct_course_class = template.name.to_s.start_with?("course_classes:")
        rewritten_fields = TEMPLATE_FIELDS.to_h do |field|
          original = template.public_send(field)
          [field, rewrite(original, direct_course_class, direction)]
        end

        if direction == :up
          unresolved_fields = rewritten_fields.filter_map do |field, text|
            field if unresolved_reference?(text, direct_course_class)
          end
          unless unresolved_fields.empty?
            message = "EmailTemplate ##{template.id} (#{template.name}) " \
              "could not rewrite: #{unresolved_fields.join(', ')}"
            puts message
            next
          end
        end

        changed = rewritten_fields.any? do |field, text|
          template.public_send(field) != text
        end
        next unless changed

        rewritten_fields.each do |field, text|
          template.public_send("#{field}=", text)
        end
        template.save!
      end
    end
  end

  def up
    migrate_templates(:up)
  end

  def down
    migrate_templates(:down)
  end
end
