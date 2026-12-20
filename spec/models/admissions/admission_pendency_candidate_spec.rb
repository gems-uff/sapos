# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A pendencia de candidato de uma fase olha so o formulario de candidato
# daquela fase. Os specs da fase (admission_phase_pendencies_spec.rb) tem um
# candidato com um resultado so, preenchido, e o mutant mostrou que os filtros
# por fase e por modo, e a leitura do is_filled, podiam sumir sem que nenhum
# deles percebesse.
RSpec.describe Admissions::AdmissionPendency, "pendência de candidato", type: :model do
  before(:each) do
    template = create_admission_template("Inscrição", { "area" => Admissions::FormField::STRING })
    @process = create_closed_admission_process(template, simple_url: "pendencia-candidato-spec")
    @phase = add_phase(@process, 1, name: "Documentos")
    @application = create_application(@process, admission_phase: @phase)
    @form = create_admission_template("Complemento", { "extra" => Admissions::FormField::STRING })
  end

  def status_da_pendencia
    Admissions::AdmissionPendency.candidate_pendencies(@phase, @application).first.status
  end

  it "fica pendente enquanto o formulário de candidato existe mas não foi preenchido" do
    create_phase_result(@application, @phase, Admissions::AdmissionPhaseResult::CANDIDATE, filled: false, template: @form)

    expect(status_da_pendencia).to eq(Admissions::AdmissionPendency::PENDENT)
  end

  it "fica pendente quando o formulário preenchido é o de outra fase" do
    outra_fase = add_phase(@process, 2, name: "Entrevista")
    create_phase_result(@application, outra_fase, Admissions::AdmissionPhaseResult::CANDIDATE, template: @form)

    expect(status_da_pendencia).to eq(Admissions::AdmissionPendency::PENDENT)
  end

  it "fica pendente quando o formulário preenchido da fase não é o de candidato" do
    create_phase_result(@application, @phase, Admissions::AdmissionPhaseResult::SHARED, template: @form)

    expect(status_da_pendencia).to eq(Admissions::AdmissionPendency::PENDENT)
  end

  it "resolve só a pendência do candidato que preencheu" do
    outra = create_application(@process, name: "Bia", admission_phase: @phase)
    Admissions::AdmissionPendency.candidate_pendencies(@phase, outra)
    create_phase_result(@application, @phase, Admissions::AdmissionPhaseResult::CANDIDATE, template: @form)

    expect(status_da_pendencia).to eq(Admissions::AdmissionPendency::OK)
    expect(outra.pendencies.find_by(mode: Admissions::AdmissionPendency::CANDIDATE).status)
      .to eq(Admissions::AdmissionPendency::PENDENT)
  end
end
