# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Ações fora do scaffold comum que leem o conjunto de campos do formulário sem
# conferir se veio. Nenhuma tela manda esses envios. A exceção que escapa do
# controller vira e-mail de erro, inclusive a que o Rails responde com 400
# (ActionController::ParameterMissing): por isso ela aqui não é resgatada, e
# derruba o exemplo. Os exemplos não escolhem a resposta, só cobram que seja uma
# recusa ou a volta à tela, e que nada seja gravado.
RSpec.describe "Envio sem os campos que a ação espera", type: :request do
  def send_form(path, params = {}, xhr: false)
    post path, params: params, xhr: xhr, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    response.status
  end

  def expect_handled(path, params = {})
    [false, true].each { |xhr| expect(send_form(path, params, xhr: xhr)).to be_between(200, 499) }
  end

  describe "pela equipe" do
    before(:each) do
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.sem.campos@ic.uff.br", "Adm")
    end

    describe "relatório configurável do edital" do
      let(:path) { custom_report_generate_admission_processes_path }

      it "gera com os campos (controle)" do
        expect(send_form(path, { record: { name: "Relatório" } })).to eq(302)
      end

      { "sem record" => {}, "com texto em record" => { record: "abc" } }.each do |label, params|
        it "trata o envio #{label}", pending: "issue #846" do
          expect_handled(path, params)
        end
      end
    end

    describe "mapeamento da candidatura em aluno e matrícula" do
      before(:each) { @application = FactoryBot.create(:admission_application) }

      let(:path) { map_student_form_create_update_admission_application_path(@application) }

      it "devolve o formulário com os dois conjuntos incompletos (controle)" do
        params = { record_student: { name: "Ana" }, record_enrollment: { enrollment_number: "M001" } }
        expect { expect(send_form(path, params)).to eq(200) }.not_to change(Student, :count)
      end

      {
        "sem os dois conjuntos" => {},
        "sem o do aluno" => { record_enrollment: { enrollment_number: "M001" } },
        "sem o da matrícula" => { record_student: { name: "Ana" } },
      }.each do |label, params|
        it "trata o envio #{label}", pending: "issue #846" do
          expect { expect_handled(path, params) }.not_to change { [Student.count, Enrollment.count] }
        end
      end
    end

    describe "documento novo" do
      let(:document) { { document_title: "Título", document_body: "Texto" } }

      it "grava com o nome do arquivo (controle)" do
        expect { send_form(reports_path, { record: document.merge(file_name: "documento") }) }
          .to change(Report, :count).by(1)
      end

      it "trata o envio sem o nome do arquivo", pending: "issue #846" do
        expect do
          expect_handled(reports_path, { record: document })
          expect_handled(reports_path, { record: document.merge(file_name: "") })
        end.not_to change(Report, :count)
      end
    end
  end

  describe "pela página pública do processo seletivo" do
    before(:each) do
      @process = FactoryBot.create(:admission_process, require_session: true,
        start_date: Date.current - 2, end_date: Date.current + 5, edit_date: Date.current + 6)
    end

    it "devolve à página quem busca uma inscrição que não existe (controle)" do
      expect(send_form(find_admissions_path, { admissions_admission_application: { email: "a@ic.uff.br", token: "x" } }))
        .to eq(302)
    end

    { "sem o conjunto" => {}, "com texto no conjunto" => { admissions_admission_application: "abc" } }
      .each do |label, params|
      it "trata a busca da inscrição #{label}", pending: "issue #846" do
        expect_handled(find_admissions_path, params)
      end

      it "trata a criação da inscrição #{label}", pending: "issue #846" do
        expect { expect_handled(admission_path(@process), params) }
          .not_to change(Admissions::AdmissionApplication, :count)
      end
    end
  end
end
