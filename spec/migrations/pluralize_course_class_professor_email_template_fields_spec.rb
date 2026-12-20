# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"
require Rails.root.join("db/migrate/20261217120000_pluralize_course_class_professor_email_template_fields.rb")

RSpec.describe PluralizeCourseClassProfessorEmailTemplateFields do
  def gravar(name, template_type, to:, subject:, body:)
    now = Time.current
    EmailTemplate.insert_all!([{
      name: name,
      template_type: template_type,
      to: to,
      subject: subject,
      body: body,
      enabled: true,
      created_at: now,
      updated_at: now
    }])
    EmailTemplate.find_by!(name: name)
  end

  def migrar(direction = :up)
    migration = described_class.new
    original = $stdout
    $stdout = StringIO.new
    migration.public_send(direction)
    $stdout.string
  ensure
    $stdout = original
  end

  it "rewrites Liquid and ERB class-professor references but preserves advisements" do
    direct = gravar(
      "course_classes:email_to_professor", "Liquid",
      to: "{{ record.professor.email }}",
      subject: "<%= record.professor.name %>",
      body: "{{ record.professor.name }}"
    )
    nested = gravar(
      "class_enrollments:email_to_professor", "ERB",
      to: "<%= record.course_class.professor.email %>",
      subject: "{{ record.course_class.professor.name }}",
      body: "<%= record.course_class.professor.name %>"
    )
    advisement = gravar(
      "advisements:email_to_advisor", "Liquid",
      to: "{{ record.professor.email }}",
      subject: "{{ record.professor.name }}",
      body: "{{ record.professor.name }}"
    )

    migrar

    expect(direct.reload).to have_attributes(
      to: "{{ record.professors_emails }}",
      subject: "<%= record.professors_names %>",
      body: "{{ record.professors_names }}"
    )
    expect(nested.reload).to have_attributes(
      to: "<%= record.course_class.professors_emails %>",
      subject: "{{ record.course_class.professors_names }}",
      body: "<%= record.course_class.professors_names %>"
    )
    expect(advisement.reload).to have_attributes(
      to: "{{ record.professor.email }}",
      subject: "{{ record.professor.name }}",
      body: "{{ record.professor.name }}"
    )
  end

  it "logs and leaves templates with unsupported safe-navigation references untouched" do
    template = gravar(
      "course_classes:email_to_professor", "ERB",
      to: "<%= record.professor&.email %>", subject: "Assunto", body: "Corpo"
    )

    output = migrar

    expect(template.reload.to).to eq("<%= record.professor&.email %>")
    expect(output).to include("EmailTemplate ##{template.id} (#{template.name})")
    expect(output).to include("could not rewrite: to")
  end

  it "reverses the converted references" do
    template = gravar(
      "course_classes:email_to_professor", "Liquid",
      to: "{{ record.professors_emails }}",
      subject: "{{ record.professors_names }}",
      body: "{{ record.professors_names }}"
    )

    migrar(:down)

    expect(template.reload).to have_attributes(
      to: "{{ record.professor.email }}",
      subject: "{{ record.professor.name }}",
      body: "{{ record.professor.name }}"
    )
  end
end
