# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Mudar a situação de uma inscrição avisa o professor da turma. A edição da
# inscrição sai antes quando a nota é nula
# (ClassEnrollmentsController#before_update_save), e a disciplina sem nota nunca
# tem nota: por essa tela a aprovação não avisa. A edição da turma e a da
# matrícula avisam.
RSpec.describe "Aviso ao professor na aprovação em disciplina sem nota", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.sem.nota@ic.uff.br", "Adm")
    @enviados = []
    allow(Notifier).to receive(:send_emails) do |notifications:|
      @enviados.concat(notifications)
      nil # entregue: send_emails devolve só o que não saiu
    end
  end

  def inscrever(com_nota:)
    curso = FactoryBot.create(:course, course_type: FactoryBot.create(:course_type, has_score: com_nota))
    @turma = FactoryBot.create(
      :course_class, course: curso, professor: FactoryBot.create(:professor, email: "prof.sem.nota@ic.uff.br")
    )
    @inscricao = FactoryBot.create(:class_enrollment, course_class: @turma)
    @enviados.clear
  end

  def pela_inscricao(campos)
    patch class_enrollment_path(@inscricao), params: { record: campos }
  end

  def na_linha(campos)
    { record: { class_enrollments: { @inscricao.id.to_s => campos.merge(id: @inscricao.id) } } }
  end

  def avisos_ao_professor
    @enviados.count { |mensagem| mensagem[:to] == "prof.sem.nota@ic.uff.br" }
  end

  describe "disciplina sem nota" do
    before(:each) { inscrever(com_nota: false) }

    it "avisa quando a aprovação vem da tela da turma (controle)" do
      patch course_class_path(@turma), params: na_linha(situation: ClassEnrollment::APPROVED)
      expect(@inscricao.reload.situation).to eq(ClassEnrollment::APPROVED)
      expect(avisos_ao_professor).to eq(1)
    end

    it "avisa quando a aprovação vem da tela da matrícula (controle)" do
      patch enrollment_path(@inscricao.enrollment), params: na_linha(situation: ClassEnrollment::APPROVED)
      expect(@inscricao.reload.situation).to eq(ClassEnrollment::APPROVED)
      expect(avisos_ao_professor).to eq(1)
    end

    it "não avisa quando a tela da inscrição não muda a situação (controle)" do
      pela_inscricao(situation: ClassEnrollment::REGISTERED, obs: "Anotação")
      expect(@inscricao.reload.obs).to eq("Anotação")
      expect(avisos_ao_professor).to eq(0)
    end

    it "avisa quando a aprovação vem da tela da inscrição", pending: "issue #828" do
      pela_inscricao(situation: ClassEnrollment::APPROVED)
      expect(@inscricao.reload.situation).to eq(ClassEnrollment::APPROVED)
      expect(avisos_ao_professor).to eq(1)
    end
  end

  it "a tela da inscrição avisa na disciplina com nota (controle)" do
    inscrever(com_nota: true)
    pela_inscricao(situation: ClassEnrollment::APPROVED, grade: "9.0")
    expect(@inscricao.reload.grade).to eq(90)
    expect(avisos_ao_professor).to eq(1)
  end
end
