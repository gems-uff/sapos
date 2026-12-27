# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Lancamento de notas pela edicao da turma (#720). Dois caminhos estavam sem
# cobertura: o e-mail ao professor, que percorre CourseClassDrop#class_enrollments
# e ClassEnrollmentDrop#full_absence_to_view, e as validacoes guardadas pela
# Ability de current_user (post_grades sem update_all_fields), que so rodam
# numa requisicao de professor.
RSpec.describe "Lancamento de notas na edicao da turma", type: :request do
  before(:each) do
    ActionMailer::Base.deliveries.clear
    @professor = FactoryBot.create(:professor, name: "Prof Turma", email: "prof_turma@ic.uff.br")
    tipo = FactoryBot.create(:course_type, has_score: true)
    curso = FactoryBot.create(:course, course_type: tipo, name: "Algoritmos")
    @turma = FactoryBot.create(:course_class, course: curso, professor: @professor, name: "Turma A")
    @aprovada = FactoryBot.create(
      :class_enrollment, course_class: @turma,
      enrollment: FactoryBot.create(:enrollment, enrollment_number: "M-APROV",
        student: FactoryBot.create(:student, name: "Aluno Aprovado"))
    )
    @faltosa = FactoryBot.create(
      :class_enrollment, course_class: @turma,
      enrollment: FactoryBot.create(:enrollment, enrollment_number: "M-FALTA",
        student: FactoryBot.create(:student, name: "Aluno Faltoso"))
    )
    ActionMailer::Base.deliveries.clear
  end

  def lanca(inscricoes, **campos_da_turma)
    put course_class_path(@turma), params: {
      record: {
        name: @turma.name, year: @turma.year, semester: @turma.semester,
        class_enrollments: inscricoes.to_h { |i, attrs| [i.id.to_s, { id: i.id.to_s }.merge(attrs)] }
      }.merge(campos_da_turma)
    }
  end

  def notas_de_aprovado_e_reprovado_por_falta
    {
      @aprovada => { situation: ClassEnrollment::APPROVED, grade: "8.5", disapproved_by_absence: "0" },
      @faltosa => { situation: ClassEnrollment::DISAPPROVED, grade: "2.0", disapproved_by_absence: "1" }
    }
  end

  def email_ao_professor
    ActionMailer::Base.deliveries.find { |m| m.to.include?("prof_turma@ic.uff.br") }
  end

  describe "pela secretaria" do
    before(:each) do
      sign_in create_confirmed_user(
        [FactoryBot.create(:role_administrador)], "adm_notas@ic.uff.br", "Adm"
      )
    end

    it "grava as notas e avisa o professor listando cada inscricao com a falta por extenso" do
      lanca(notas_de_aprovado_e_reprovado_por_falta)

      expect(@aprovada.reload.grade).to eq(85)
      expect(@faltosa.reload.disapproved_by_absence).to be(true)
      mensagem = email_ao_professor
      corpo = (mensagem.text_part || mensagem).body.decoded
      reprovado = I18n.t("activerecord.attributes.class_enrollment.disapproved_by_absence")
      expect(corpo).to include("Aluno Aprovado")
      expect(corpo).to include("#{ClassEnrollment::APPROVED}* - 8.5* (#{I18n.t("active_scaffold.false")} #{reprovado}")
      expect(corpo).to include("Aluno Faltoso")
      expect(corpo).to include("#{ClassEnrollment::DISAPPROVED}* - 2.0* (#{reprovado}*)")
    end

    # Controle da observacao recusada ao professor (#797).
    it "altera a observacao da inscricao" do
      @aprovada.update!(obs: "PROPOSTA OK")

      lanca({ @aprovada => { situation: ClassEnrollment::REGISTERED, obs: "" },
              @faltosa => { situation: ClassEnrollment::REGISTERED, obs: "Isenção" } })

      expect(@aprovada.reload.obs).to be_blank
      expect(@faltosa.reload.obs).to eq("Isenção")
    end

    it "nao avisa o professor quando nenhuma nota muda" do
      lanca({ @aprovada => { situation: ClassEnrollment::REGISTERED } })

      expect(response).to have_http_status(:found)
      expect(email_ao_professor).to be_nil
    end
  end

  describe "pelo professor da turma" do
    before(:each) do
      FactoryBot.create(:custom_variable, variable: "professor_login_can_post_grades", value: "yes_all_semesters")
      sign_in create_confirmed_user(
        [FactoryBot.create(:role_professor)], "prof_turma@ic.uff.br", "Prof Turma", professor: @professor
      )
    end

    it "grava a nota quando so os campos permitidos mudam" do
      lanca(notas_de_aprovado_e_reprovado_por_falta)

      expect(@aprovada.reload.situation).to eq(ClassEnrollment::APPROVED)
      expect(@aprovada.grade).to eq(85)
      expect(email_ao_professor).to be_present
    end

    it "recusa a mudanca de um campo da turma e nao grava as notas" do
      lanca(notas_de_aprovado_e_reprovado_por_falta, name: "Turma Renomeada")

      expect(@turma.reload.name).to eq("Turma A")
      expect(@aprovada.reload.situation).to eq(ClassEnrollment::REGISTERED)
      expect(response.body).to include(
        CGI.escapeHTML(I18n.t("activerecord.errors.models.course_class.changes_to_disallowed_fields"))
      )
    end

    # O formulario leva escondidas a marca de nota fora do CR e a justificativa
    # dela, que nasce vazia e volta como nil: a troca nao pode travar o
    # lancamento, nem deixar passar a marca que venha junto.
    describe "nota fora do CR, escondida no formulario" do
      def lanca_pela_inscricao(**escondidos)
        put class_enrollment_path(@aprovada), params: { record: {
          situation: ClassEnrollment::APPROVED, grade: "8.5", disapproved_by_absence: "0"
        }.merge(escondidos) }
      end

      it "grava a nota com os campos escondidos como o formulario os traz" do
        lanca_pela_inscricao(grade_not_count_in_gpr: "0", justification_grade_not_count_in_gpr: "")

        expect(@aprovada.reload.grade).to eq(85)
      end

      it "recusa a marca que vem com a justificativa vazia, e nao grava a nota" do
        lanca_pela_inscricao(grade_not_count_in_gpr: "1", justification_grade_not_count_in_gpr: "")

        expect(@aprovada.reload.grade_not_count_in_gpr).to be(false)
        expect(@aprovada.grade).to be_nil
      end
    end

    # A observacao da inscricao e anotacao da secretaria, e consulta a usa
    # como marca (#797). A secretaria a altera; ver "pela secretaria".
    describe "observacao da inscricao" do
      before(:each) do
        @aprovada.update!(obs: "PROPOSTA OK")
      end

      # O formulario dele nao traz a coluna, e o active_scaffold descarta o
      # parametro dela: as notas que vieram junto gravam.
      it "nao apaga a anotacao e grava as notas que vieram junto" do
        lanca({ @aprovada => { situation: ClassEnrollment::APPROVED, grade: "8.5", obs: "" },
                @faltosa => { situation: ClassEnrollment::REGISTERED } })

        expect(@aprovada.reload.obs).to eq("PROPOSTA OK")
        expect(@aprovada.situation).to eq(ClassEnrollment::APPROVED)
      end

      it "nao escreve anotacao onde nao havia" do
        lanca({ @aprovada => { situation: ClassEnrollment::REGISTERED },
                @faltosa => { situation: ClassEnrollment::REGISTERED, obs: "PROPOSTA OK" } })

        expect(@faltosa.reload.obs).to be_blank
      end

      it "nao altera a anotacao pela edicao da inscricao" do
        put class_enrollment_path(@aprovada), params: { record: { obs: "" } }

        expect(@aprovada.reload.obs).to eq("PROPOSTA OK")
      end

      # Formulario aberto antes da mudanca ainda manda a observacao: a nota
      # grava, e a anotacao fica.
      it "grava a nota que vem junto com a observacao pela edicao da inscricao" do
        put class_enrollment_path(@aprovada),
          params: { record: { situation: ClassEnrollment::APPROVED, grade: "8.5", obs: "" } }

        expect(@aprovada.reload.grade).to eq(85)
        expect(@aprovada.obs).to eq("PROPOSTA OK")
      end
    end

    it "recusa a troca da matricula de uma inscricao" do
      outra = FactoryBot.create(:enrollment, enrollment_number: "M-OUTRA")

      lanca({ @aprovada => { enrollment: outra.id.to_s } })

      expect(@aprovada.reload.enrollment.enrollment_number).to eq("M-APROV")
    end

    # O subformulário grava a associação inteira: a inscrição que não vem no
    # envio sai da turma, e com dependent: :destroy é apagada. O professor que
    # lança nota não apaga inscrição.
    describe "inscricao que nao vem no envio" do
      it "nao apaga a inscricao que ficou de fora, nem grava as notas das outras" do
        expect {
          lanca({ @aprovada => { situation: ClassEnrollment::APPROVED, grade: "8.5", disapproved_by_absence: "0" } })
        }.not_to change { ClassEnrollment.where(course_class_id: @turma.id).count }

        expect(ClassEnrollment.exists?(@faltosa.id)).to be(true)
        expect(@aprovada.reload.situation).to eq(ClassEnrollment::REGISTERED)
        expect(response.body).to include(
          CGI.escapeHTML(I18n.t("activerecord.errors.models.course_class.class_enrollment_removal_not_allowed"))
        )
      end

      # A recusa vem antes da remoção: a inscrição não chega a ser apagada, e
      # o que a exclusão dispara (o aviso de inscrição removida ao professor,
      # no período de ajuste) não roda.
      it "nao chega a apagar a inscricao, nem dispara o que a exclusao dispara" do
        expect_any_instance_of(ClassEnrollment).not_to receive(:notify_professor)

        lanca({ @aprovada => { situation: ClassEnrollment::REGISTERED } })

        expect(ClassEnrollment.exists?(@faltosa.id)).to be(true)
      end

      it "nao apaga as inscricoes quando o envio diz que nao ha nenhuma" do
        expect {
          put course_class_path(@turma), params: { record: {
            name: @turma.name, year: @turma.year, semester: @turma.semester, class_enrollments: { "0" => "" }
          } }
        }.not_to change { ClassEnrollment.where(course_class_id: @turma.id).count }
      end
    end

    # A guarda das validacoes perguntava ao Ability sobre o registro ja
    # alterado: trocado o dono, a turma deixava de ser do professor, a guarda
    # respondia que ele nao lancava nota ali, e a validacao nao rodava.
    describe "troca de dono" do
      before(:each) do
        @outro = FactoryBot.create(:professor, name: "Outro Prof")
        @turma_do_outro = FactoryBot.create(
          :course_class, course: @turma.course, professor: @outro, name: "Turma B"
        )
      end

      it "recusa passar a turma a outro professor" do
        lanca({}, professor: @outro.id.to_s)

        expect(@turma.reload.professor).to eq(@professor)
      end

      it "recusa passar a turma a outro professor junto com as notas, sem gravar as notas" do
        lanca(notas_de_aprovado_e_reprovado_por_falta, professor: @outro.id.to_s)

        expect(@turma.reload.professor).to eq(@professor)
        expect(@aprovada.reload.situation).to eq(ClassEnrollment::REGISTERED)
      end

      it "recusa passar a turma a outro professor pela edicao de uma coluna" do
        post update_column_course_class_path(@turma), params: { column: "professor", value: @outro.id.to_s }, xhr: true

        expect(@turma.reload.professor).to eq(@professor)
      end

      it "recusa mover a inscricao para a turma de outro professor" do
        put class_enrollment_path(@aprovada), params: { record: { course_class: @turma_do_outro.id.to_s } }

        expect(@aprovada.reload.course_class).to eq(@turma)
      end

      it "recusa mover a inscricao para a turma de outro professor pela edicao de uma coluna" do
        post update_column_class_enrollment_path(@aprovada),
          params: { column: "course_class", value: @turma_do_outro.id.to_s }, xhr: true

        expect(@aprovada.reload.course_class).to eq(@turma)
      end
    end
  end
end
