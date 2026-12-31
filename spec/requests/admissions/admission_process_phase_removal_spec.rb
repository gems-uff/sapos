# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Tirar a fase do edital pelo formulário apaga a ligação entre os dois. Solta,
# sem edital, ela derrubava o formulário de todos os editais, pelo rótulo. A fase
# em que há candidatura do edital, ou da qual alguma tem parecer ou resultado
# preenchido, não sai. Excluir o edital que tem fases segue recusado.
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

  describe "com candidatura" do
    before(:each) do
      @phase = @interview.admission_phase
      @process.reload
    end

    def apply(phase, **attrs)
      email = "candidatura-#{SecureRandom.hex(3)}@example.com"
      FactoryBot.create(:admission_application, admission_process: @process, admission_phase: phase, email: email, **attrs)
    end

    def fill(factory, application, is_filled: true)
      form = FactoryBot.create(:filled_form, is_filled: is_filled)
      FactoryBot.create(factory, admission_phase: @phase, admission_application: application, filled_form: form)
    end

    def expect_refusal(*messages)
      expect(@process.reload.name).to eq("Edital")
      expect(phase_names).to contain_exactly("Entrevista", "Prova")
      expect(CGI.unescapeHTML(response.body)).to include(*messages)
    end

    it "na fase, recusa o envio inteiro, e a candidatura segue: abre, consolida e desfaz" do
      application = apply(@phase)
      save_process(name: "Nome Novo", phases: rows(@exam))

      expect_refusal("Não é possível tirar a fase Entrevista do edital: há 1 candidatura nela.")
      get edit_admission_application_path(application), params: { override: true }
      expect(response).to have_http_status(:ok)
      post consolidate_phase_admission_process_path(@process), params: { consolidate_phase_id: @phase.id }
      expect(flash[:error]).to be_nil
      expect(application.reload.admission_phase).to eq(@exam.admission_phase)
      application.undo_consolidation
      expect(application.reload.admission_phase).to eq(@phase)
    end

    it "na fase e já decidida, recusa também, e diz quantas são" do
      apply(@phase, status: Admissions::AdmissionApplication::REPROVED)
      apply(@phase)
      save_process(name: "Nome Novo", phases: rows(@exam))

      expect_refusal("Não é possível tirar a fase Entrevista do edital: há 2 candidaturas nela.")
    end

    it "devolve ao formulário a linha da fase recusada, no lugar dela, com a linha nova que tomou a mesma ordem" do
      apply(@phase)
      essay = FactoryBot.create(:admission_phase, name: "Redação")
      [@interview, @exam].each.with_index(1) { |link, order| link.update!(order: order) }
      save_process(phases: rows(@exam).merge("1000" => { admission_phase: essay.id.to_s, order: "1" }))

      expect(response).to have_http_status(:ok)
      lines = Nokogiri::HTML(response.body).css(".phases-sub-form tr.association-record")
      shown = lines.map { |line| JSON.parse(line.at_css("input.recordselect")["data-rs-options"])["label"] }
      expect(shown).to eq(["Entrevista", "Redação", "Prova"])
    end

    { "parecer" => :admission_phase_evaluation, "resultado" => :admission_phase_result }.each do |name, factory|
      it "que já passou pela fase e tem #{name} preenchido dela, recusa" do
        fill(factory, apply(@exam.admission_phase))
        save_process(name: "Nome Novo", phases: rows(@exam))

        expect_refusal("Não é possível tirar a fase Entrevista do edital: 1 candidatura que já passou por ela tem parecer")
      end
    end

    it "conta cada candidatura uma vez, separando a que está na fase da que passou por ela" do
      apply(@phase).then { |application| fill(:admission_phase_result, application) }
      2.times do
        application = apply(@exam.admission_phase)
        fill(:admission_phase_evaluation, application)
        fill(:admission_phase_result, application)
      end
      save_process(name: "Nome Novo", phases: rows(@exam))

      expect_refusal("há 1 candidatura nela", "2 candidaturas que já passaram por ela têm parecer")
    end

    it "que já passou pela fase sem nada preenchido nela, apaga a ligação, e a candidatura segue abrindo" do
      application = apply(@exam.admission_phase)
      pendency = FactoryBot.create(:admission_pendency, admission_phase: @phase, admission_application: application)
      result = fill(:admission_phase_result, application, is_filled: false)
      save_process(phases: rows(@exam))

      expect(phase_names).to eq(["Prova"])
      expect([pendency, result].map { |record| record.reload.admission_phase }).to all(eq(@phase))
      get edit_admission_application_path(application), params: { override: true }
      expect(response).to have_http_status(:ok)
    end

    it "de outro edital na mesma fase, apaga a ligação" do
      other = FactoryBot.create(:admission_process, name: "Outro")
      application = FactoryBot.create(:admission_application, admission_process: other, admission_phase: @phase)
      fill(:admission_phase_result, application)
      save_process(phases: rows(@exam))

      expect(phase_names).to eq(["Prova"])
    end

    it "recusa trocar a fase por outra na mesma linha" do
      apply(@phase)
      essay = FactoryBot.create(:admission_phase, name: "Redação")
      save_process(name: "Nome Novo", phases: rows(@exam).merge(
        @interview.id.to_s => { id: @interview.id.to_s, admission_phase: essay.id.to_s }
      ))

      expect_refusal("Não é possível tirar a fase Entrevista do edital: há 1 candidatura nela.")
    end

    it "grava o envio em que a fase muda de linha e continua no edital" do
      apply(@phase)
      save_process(phases: rows(@exam).merge("1000" => { admission_phase: @phase.id.to_s }))

      expect(phase_names).to contain_exactly("Entrevista", "Prova")
      expect(Admissions::AdmissionProcessPhase.exists?(@interview.id)).to be(false)
    end

    it "grava a troca de ordem das fases" do
      apply(@phase)
      save_process(phases: {
        @interview.id.to_s => { id: @interview.id.to_s, order: "2" }, @exam.id.to_s => { id: @exam.id.to_s, order: "1" },
      })

      expect(@process.reload.phases.order(:order).to_a).to eq([@exam, @interview])
    end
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

    it "e com candidatura, recusa pela candidatura" do
      FactoryBot.create(:admission_application, admission_process: @process, admission_phase: @interview.admission_phase)
      save_process(phases: rows(@exam), rankings: rows(@ranking))

      expect(response.body).to include("há 1 candidatura nela")
      expect(response.body).not_to include("Fase deve fazer parte de edital")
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
