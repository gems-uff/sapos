# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Tirar a fase do edital pelo formulário apaga a ligação entre os dois. Solta,
# sem edital, ela derrubava o formulário de todos os editais, pelo rótulo. O que
# a seleção já produziu na fase aponta para a fase e para a candidatura, não
# para a ligação, e continua no banco. Excluir o edital que tem fases segue
# recusado.
RSpec.describe "Fase removida no formulário do edital", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_secretaria)], "sec.edital@ic.uff.br", "Sec")
    @process = FactoryBot.create(:admission_process, name: "Edital")
    @interview, @exam = ["Entrevista", "Prova"].map do |name|
      phase = FactoryBot.create(:admission_phase, name: name)
      FactoryBot.create(:admission_process_phase, admission_process: @process, admission_phase: phase)
    end
  end

  def rows(*records)
    { "0" => "" }.merge(records.to_h { |record| [record.id.to_s, { id: record.id.to_s }] })
  end

  def save_process(**record)
    put admission_process_path(@process), params: { record: record }
  end

  def phase_names
    @process.reload.phases.map { |link| link.admission_phase.name }
  end

  def expect_form_to_open(path)
    get path, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    expect(response).to have_http_status(:ok)
  end

  it "sem tirar nenhuma, as duas ficam (controle)" do
    save_process(name: "Nome Novo", phases: rows(@interview, @exam))
    expect(@process.reload.name).to eq("Nome Novo")
    expect(phase_names).to contain_exactly("Entrevista", "Prova")
  end

  it "apaga a ligação, com a versão de remoção, e os formulários de edital seguem abrindo" do
    save_process(phases: rows(@exam))

    expect(phase_names).to eq(["Prova"])
    expect(Admissions::AdmissionProcessPhase.pluck(:id)).to eq([@exam.id])
    expect(PaperTrail::Version.where(item_type: "Admissions::AdmissionProcessPhase", item_id: @interview.id,
                                     event: "destroy").count).to eq(1)
    expect_form_to_open(edit_admission_process_path(@process))
    expect_form_to_open(new_admission_process_path)
  end

  it "troca uma fase por outra no mesmo envio" do
    essay = FactoryBot.create(:admission_phase, name: "Redação")
    save_process(phases: rows(@exam).merge("1000" => { admission_phase: essay.id.to_s }))

    expect(phase_names).to contain_exactly("Prova", "Redação")
    expect(Admissions::AdmissionProcessPhase.count).to eq(2)
  end

  it "guarda a candidatura, o resultado, o parecer e a pendência da fase removida" do
    phase = @interview.admission_phase
    application = FactoryBot.create(:admission_application, admission_process: @process, admission_phase: phase)
    kept = [
      application,
      FactoryBot.create(:admission_phase_result, admission_phase: phase, admission_application: application),
      FactoryBot.create(:admission_phase_evaluation, admission_phase: phase, admission_application: application),
      FactoryBot.create(:admission_pendency, admission_phase: phase, admission_application: application),
    ]
    save_process(phases: rows(@exam))

    expect(phase_names).to eq(["Prova"])
    expect(kept.map { |record| record.class.find_by(id: record.id)&.admission_phase_id }).to all(eq(phase.id))
  end

  describe "com ranking na fase" do
    before(:each) do
      @ranking = FactoryBot.create(
        :admission_process_ranking, admission_process: @process.reload, admission_phase: @interview.admission_phase
      )
    end

    it "recusa tirar só a fase, e ela continua no edital" do
      save_process(name: "Nome Novo", phases: rows(@exam), rankings: rows(@ranking))

      expect(response.body).to include("Fase deve fazer parte de edital")
      expect(@process.reload.name).to eq("Edital")
      expect(phase_names).to contain_exactly("Entrevista", "Prova")
    end

    it "tira a fase e o ranking no mesmo envio" do
      save_process(phases: rows(@exam), rankings: rows)

      expect(phase_names).to eq(["Prova"])
      expect(@process.rankings).to be_empty
    end
  end

  # A linha é apagada ao aplicar o envio, antes de o edital ser validado.
  it "não apaga a fase quando o envio é recusado por outro motivo" do
    save_process(name: "", phases: rows(@exam))

    expect(response).to have_http_status(:ok)
    expect(phase_names).to contain_exactly("Entrevista", "Prova")
  end

  it "segue recusando excluir o edital com fases" do
    delete admission_process_path(@process)

    expect(Admissions::AdmissionProcess.exists?(@process.id)).to be(true)
    expect(phase_names).to contain_exactly("Entrevista", "Prova")
  end
end
