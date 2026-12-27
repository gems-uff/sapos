# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O professor que lança nota altera nota, situação e reprovação por falta, e
# nada mais (#797). A validação só roda com um usuário corrente, que no sistema
# vem da requisição; aqui ele é posto à mão, e o registro passa pela validação
# inteira. O mesmo pela tela está em
# spec/requests/course_classes/grades_update_spec.rb.
RSpec.describe ClassEnrollment, "campos que o professor altera ao lancar notas", type: :model do
  before(:each) do
    FactoryBot.create(:custom_variable, variable: "professor_login_can_post_grades", value: "yes_all_semesters")
    @professor = FactoryBot.create(:professor)
    @turma = turma_de(@professor)
    @inscricao = FactoryBot.create(:class_enrollment, course_class: @turma)
    @usuario = create_confirmed_user(
      [FactoryBot.create(:role_professor)], "prof_campos@ic.uff.br", "Prof", professor: @professor
    )
  end

  after(:each) { ActiveScaffold::Registry.current_user_proc = nil }

  def turma_de(professor)
    curso = FactoryBot.create(:course, course_type: FactoryBot.create(:course_type, has_score: true))
    FactoryBot.create(:course_class, course: curso, professor: professor)
  end

  # Registro lido do banco, já com o professor como usuário corrente.
  def inscricao_aberta_pelo_professor
    ActiveScaffold::Registry.current_user_proc = -> { @usuario }
    ClassEnrollment.find(@inscricao.id)
  end

  # Os três campos do professor mudam juntos: o campo proibido que vier depois
  # deles, em qualquer ordem de colunas, tem de ser visto.
  def lancamento
    { situation: ClassEnrollment::DISAPPROVED, grade: "2.0", disapproved_by_absence: true }
  end

  def recusas(inscricao)
    inscricao.valid?
    inscricao.errors[:base]
  end

  it "aceita nota, situacao e reprovacao por falta" do
    inscricao = inscricao_aberta_pelo_professor

    expect(inscricao.update(lancamento)).to be(true)
    expect(@inscricao.reload).to have_attributes(
      situation: ClassEnrollment::DISAPPROVED, grade: 20, disapproved_by_absence: true
    )
  end

  {
    "a matricula" => -> { { enrollment: FactoryBot.create(:enrollment) } },
    "a turma" => -> { { course_class: turma_de(@professor) } },
    "a marca de nota fora do CR" => -> { { grade_not_count_in_gpr: true } },
    "a justificativa da nota fora do CR" => -> { { justification_grade_not_count_in_gpr: "Isento" } },
    "a observacao" => -> { { obs: "PROPOSTA OK" } }
  }.each do |campo, mudanca|
    it "recusa #{campo} junto com o lancamento, e nada grava" do
      proibido = instance_exec(&mudanca)
      inscricao = inscricao_aberta_pelo_professor

      expect(inscricao.update(lancamento.merge(proibido))).to be(false)
      expect(inscricao.errors[:base].size).to eq(1)
      expect(@inscricao.reload).to have_attributes(situation: ClassEnrollment::REGISTERED, grade: nil)
    end
  end

  # A justificativa nasce como texto vazio, e o formulário, que a leva
  # escondida, a devolve como nil: a troca não é do professor e não conta.
  describe "justificativa vazia que o formulario devolve como nil" do
    before(:each) do
      expect(@inscricao.reload.justification_grade_not_count_in_gpr).to eq("")
    end

    it "nao impede o lancamento" do
      inscricao = inscricao_aberta_pelo_professor

      expect(inscricao.update(lancamento.merge(justification_grade_not_count_in_gpr: nil))).to be(true)
      expect(@inscricao.reload.grade).to eq(20)
    end

    it "nao deixa passar a marca de nota fora do CR que veio junto" do
      inscricao = inscricao_aberta_pelo_professor
      inscricao.assign_attributes(
        lancamento.merge(justification_grade_not_count_in_gpr: nil, grade_not_count_in_gpr: true)
      )

      expect(recusas(inscricao).size).to eq(1)
    end

    it "nao deixa passar a observacao que veio junto" do
      inscricao = inscricao_aberta_pelo_professor
      inscricao.assign_attributes(
        lancamento.merge(justification_grade_not_count_in_gpr: nil, obs: "PROPOSTA OK")
      )

      expect(recusas(inscricao).size).to eq(1)
    end
  end

  it "recusa apagar a justificativa que a secretaria escreveu" do
    @inscricao.update!(grade_not_count_in_gpr: true, justification_grade_not_count_in_gpr: "Isento")
    inscricao = inscricao_aberta_pelo_professor
    inscricao.assign_attributes(lancamento.merge(justification_grade_not_count_in_gpr: nil))

    expect(recusas(inscricao).size).to eq(1)
  end
end
