# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O processo seletivo define o mínimo e o máximo de cartas. A quantidade é
# cobrada no envio da inscrição pelo candidato e quando alguém acrescenta ou
# remove carta (AdmissionApplication#letter_quantity_due?), sem contar a que
# sai naquele envio. A candidatura enviada antes de o edital mudar o mínimo
# recebe parecer, é cancelada, consolidada, avança de fase, volta e vira aluno
# como as outras (issue #809).
RSpec.describe "Quantidade de cartas da candidatura", type: :request do
  before(:each) do
    allow(Notifier).to receive(:send_emails)
    @carta = create_admission_template(
      "Carta", { "Texto" => Admissions::FormField::STRING },
      template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
    )
    @processo = create_closed_admission_process(
      create_admission_template("Inscricao", { "Dado" => Admissions::FormField::STRING }),
      simple_url: "quantidade-de-cartas", letter_template: @carta, min_letters: 0, max_letters: 3, staff_can_edit: true
    )
    @parecer = create_admission_template("Parecer do membro", { "Nota" => Admissions::FormField::NUMBER })
    @fase = add_phase(@processo, 1, member_form: @parecer)
    @seguinte = add_phase(@processo, 2)
    @membro = professor_user("quantidade-membro@ic.uff.br")
    [@fase, @seguinte].each { |fase| add_committee(fase, [@membro]) }
    @administrador = create_confirmed_user(
      [FactoryBot.create(:role_administrador)], "quantidade-adm@ic.uff.br", "Adm"
    )
    @com_carta = candidatura("Com Carta", cartas: 1)
  end

  def candidatura(nome, cartas:)
    inscricao = create_application(@processo, name: nome, fields: { "Dado" => "dado" }, admission_phase: @fase)
    cartas.times { |indice| pedir_carta(inscricao, "recomendador#{indice}@example.com") }
    @fase.create_pendencies_for_candidate(inscricao)
    inscricao
  end

  def pedir_carta(inscricao, email)
    FactoryBot.create(
      :letter_request, admission_application: inscricao, name: "Recomendador", email: email,
      filled_form: FactoryBot.create(:filled_form, form_template: @carta, is_filled: true)
    )
  end

  def exigir_uma_carta
    @processo.update!(min_letters: 1)
  end

  def dar_parecer(inscricao)
    put admission_application_path(inscricao), xhr: true, params: {
      can_edit_override: "",
      record: { evaluations_attributes: { "0" => {
        user_id: @membro.id, admission_phase_id: @fase.id,
        filled_form_attributes: {
          enable_submission: "1",
          fields_attributes: { "0" => { form_field_id: @parecer.fields.first.id, value: "9" } },
        },
      } } },
    }
  end

  def pareceres_gravados(inscricao)
    inscricao.evaluations.reload.count { |avaliacao| avaliacao.filled_form.is_filled }
  end

  # Consolida a fase com a escolha da tela para as candidaturas pendentes.
  def consolidar(pendentes)
    escolhas = Admissions::AdmissionPendency::PENDENCY_QUERIES.to_h { |chave, _| [chave, pendentes] }
    post consolidate_phase_admission_process_path(@processo), params: { consolidate_phase_id: @fase.id, **escolhas }
  end

  def remover_uma_carta(inscricao)
    put admission_application_path(inscricao), xhr: true, params: {
      can_edit_override: "1",
      record: { letter_requests_attributes: {
        "0" => { id: inscricao.letter_requests.order(:id).last.id, _destroy: "1" },
      } },
    }
  end

  def cartas(inscricao)
    Admissions::LetterRequest.where(admission_application_id: inscricao.id).count
  end

  # O formulário de inscrição com `valor` no campo dele.
  def formulario(valor, inscricao = nil)
    campo = @processo.form_template.fields.sole
    gravado = inscricao&.filled_form&.fields&.find_by(form_field_id: campo.id)
    {
      id: inscricao&.filled_form&.id, enable_submission: "1",
      fields_attributes: { "0" => { id: gravado&.id, form_field_id: campo.id, value: valor }.compact },
    }.compact
  end

  def editar_dado(inscricao, valor, override: "")
    put admission_application_path(inscricao), xhr: true, params: {
      can_edit_override: override, record: { filled_form_attributes: formulario(valor, inscricao) },
    }
  end

  def dado(inscricao)
    inscricao.filled_form.fields.reload.sole.value
  end

  def aviso(chave, quantidade)
    I18n.t("activerecord.errors.models.admissions/admission_application.#{chave}", count: quantidade)
  end

  em_lote = {
    "reprove" => Admissions::AdmissionApplication::REPROVED,
    "cancel" => Admissions::AdmissionApplication::CANCELED,
  }

  # Controles do cenário: as mesmas operações com a quantidade certa.
  describe "candidatura com a carta exigida" do
    before(:each) { exigir_uma_carta }

    it "recebe o parecer do membro da comissao" do
      sign_in @membro

      dar_parecer(@com_carta)

      expect(pareceres_gravados(@com_carta)).to eq(1)
    end

    it "e cancelada pela lista" do
      sign_in @administrador

      put cancel_admission_application_path(@com_carta)

      expect(@com_carta.reload.status).to eq(Admissions::AdmissionApplication::CANCELED)
    end

    em_lote.each do |escolha, situacao|
      it "fica #{situacao} pela consolidacao" do
        sign_in @administrador

        consolidar(escolha)

        expect(@com_carta.reload.status).to eq(situacao)
      end
    end

    it "avanca de fase pela consolidacao" do
      sign_in @administrador

      consolidar("consolidate")

      expect(@com_carta.reload.admission_phase).to eq(@seguinte)
    end
  end

  describe "candidatura enviada antes de o processo exigir a carta" do
    before(:each) do
      @sem_carta = candidatura("Sem Carta", cartas: 0)
      exigir_uma_carta
    end

    it "recebe o parecer do membro da comissao" do
      sign_in @membro

      dar_parecer(@sem_carta)

      expect(pareceres_gravados(@sem_carta)).to eq(1)
    end

    it "e cancelada pela lista" do
      sign_in @administrador

      put cancel_admission_application_path(@sem_carta)

      expect(@sem_carta.reload.status).to eq(Admissions::AdmissionApplication::CANCELED)
    end

    em_lote.each do |escolha, situacao|
      it "fica #{situacao} pela consolidacao" do
        sign_in @administrador

        consolidar(escolha)

        expect(@sem_carta.reload.status).to eq(situacao)
      end
    end

    it "avanca de fase pela consolidacao, junto com as outras" do
      sign_in @administrador

      consolidar("consolidate")

      expect([@com_carta, @sem_carta].map { |inscricao| inscricao.reload.admission_phase }).to eq([@seguinte, @seguinte])
      expect(@sem_carta.status).to be_nil
    end

    # O edital que quer barrar quem não tem a carta diz isso na fase.
    it "e reprovada pela fase que exige a carta na condicao de aprovacao" do
      @fase.update!(
        approval_condition: field_condition("Recomendações solicitadas", Admissions::FormCondition::GE, "1")
      )
      sign_in @administrador

      consolidar("consolidate")

      expect(@sem_carta.reload.status).to eq(Admissions::AdmissionApplication::REPROVED)
      expect(@com_carta.reload.admission_phase).to eq(@seguinte)
    end

    it "entra na primeira fase pela consolidacao das inscricoes" do
      @sem_carta.update_columns(admission_phase_id: nil)
      sign_in @administrador

      post consolidate_phase_admission_process_path(@processo), params: { consolidate_phase_id: 0 }

      expect(@sem_carta.reload.admission_phase).to eq(@fase)
    end

    it "volta de fase quando a consolidacao e desfeita" do
      @processo.update!(staff_can_undo: true)
      @sem_carta.update_columns(admission_phase_id: @seguinte.id)
      sign_in @administrador

      put undo_consolidation_admission_application_path(@sem_carta)

      expect(@sem_carta.reload.admission_phase).to eq(@fase)
    end

    it "e editada pela comissao na fase que abre a inscricao a ela" do
      @fase.update!(can_edit_candidate: true)
      sign_in @membro

      editar_dado(@sem_carta, "corrigido")

      expect(dado(@sem_carta)).to eq("corrigido")
    end

    # O envio sem a linha em branco da carta que falta. A tela a manda, e com
    # ela a edição total ainda falha (issue #792).
    it "e editada pela edicao total quando o envio nao mexe nas cartas" do
      sign_in @administrador

      editar_dado(@sem_carta, "corrigido", override: "1")

      expect(dado(@sem_carta)).to eq("corrigido")
    end

    it "e mapeada para aluno e matricula" do
      sign_in @administrador
      situacao, nivel = FactoryBot.create(:enrollment_status), FactoryBot.create(:level)

      post map_student_form_create_update_admission_application_path(@sem_carta), params: {
        record_student: { name: "Sem Carta", cpf: "cpf-sem-carta" },
        record_enrollment: {
          enrollment_number: "M-sem-carta", enrollment_status: situacao.id, level: nivel.id,
          "admission_date(1i)" => "2024", "admission_date(2i)" => "1", "admission_date(3i)" => "1",
        },
      }

      expect(@sem_carta.reload.enrollment&.enrollment_number).to eq("M-sem-carta")
      expect(@sem_carta.student&.name).to eq("Sem Carta")
    end

    it "tem a troca de e-mail confirmada pelo link" do
      codigo = "codigo-do-link"
      @sem_carta.update_columns(
        pending_email: "novo@example.com", email_change_sent_at: Time.current,
        email_change_digest: Admissions::AdmissionApplication.email_change_digest_of(codigo)
      )

      put admission_email_change_path(id: codigo)

      expect(@sem_carta.reload.email).to eq("novo@example.com")
    end
  end

  # Fora da quantidade para mais: o máximo do processo baixou depois do envio.
  it "da o parecer da candidatura com mais cartas do que o novo maximo" do
    pedir_carta(@com_carta, "outro@example.com")
    @processo.update!(max_letters: 1)
    sign_in @membro

    dar_parecer(@com_carta)

    expect(pareceres_gravados(@com_carta)).to eq(1)
  end

  describe "remocao de carta pela edicao total" do
    before(:each) { sign_in @administrador }

    # Controle do cenário.
    it "remove a carta quando a quantidade continua dentro dos limites" do
      pedir_carta(@com_carta, "outro@example.com")

      remover_uma_carta(@com_carta)

      expect(cartas(@com_carta)).to eq(1)
    end

    it "remove a carta que passa do maximo" do
      pedir_carta(@com_carta, "outro@example.com")
      @processo.update!(max_letters: 1)

      remover_uma_carta(@com_carta)

      expect(cartas(@com_carta)).to eq(1)
    end

    it "recusa remover a carta que deixa a candidatura abaixo do minimo" do
      exigir_uma_carta

      remover_uma_carta(@com_carta)

      expect(cartas(@com_carta)).to eq(1)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(aviso(:min_letters, 1))
    end
  end

  describe "acrescimo de carta pela edicao total" do
    before(:each) { sign_in @administrador }

    def acrescentar_uma_carta(inscricao)
      put admission_application_path(inscricao), xhr: true, params: {
        can_edit_override: "1",
        record: { letter_requests_attributes: { "0" => { name: "Nova", email: "nova@example.com" } } },
      }
    end

    it "acrescenta a carta que cabe nos limites" do
      acrescentar_uma_carta(@com_carta)

      expect(cartas(@com_carta)).to eq(2)
    end

    it "recusa a carta que passa do maximo" do
      @processo.update!(max_letters: 1)

      acrescentar_uma_carta(@com_carta)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(aviso(:max_letters, 1))
      expect(cartas(@com_carta)).to eq(1)
    end

    it "recusa a carta que ainda deixa a candidatura abaixo do minimo" do
      @processo.update!(min_letters: 3)

      acrescentar_uma_carta(@com_carta)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(aviso(:min_letters, 3))
      expect(cartas(@com_carta)).to eq(1)
    end
  end

  describe "envio pelo candidato" do
    before(:each) do
      allow(ExceptionNotifier).to receive(:notify_exception)
      @processo.update!(
        end_date: Date.current + 5.days, edit_date: Date.current + 5.days, min_letters: 1, max_letters: 1
      )
    end

    def inscrever(cartas)
      submit_application(
        @processo, name: "Nova", email: "nova-inscricao@example.com",
        filled_form_attributes: formulario("dado"), letter_requests_attributes: cartas
      )
    end

    # Inscrição já enviada, que ainda não entrou em fase nenhuma.
    def inscrita(cartas:)
      candidatura("Inscrita", cartas: cartas).tap { |inscricao| inscricao.update_columns(admission_phase_id: nil) }
    end

    def reenviar(inscricao, cartas, valor: "corrigido")
      enter_application(inscricao)
      put admission_apply_path(admission_id: @processo.simple_id, id: inscricao.token), params: { record: {
        filled_form_attributes: formulario(valor, inscricao), letter_requests_attributes: cartas,
      } }
    end

    def nova_carta(email = "nova-carta@example.com")
      { name: "Nova", email: email }
    end

    # A inscrição começada no edital continua não enviada, sem carta nenhuma.
    def espera_nao_enviada(inscricao)
      expect(inscricao.filled_form.is_filled).to be(false)
      expect(cartas(inscricao)).to eq(0)
    end

    def espera_recusa(chave)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(aviso(chave, 1))
    end

    it "grava a inscricao com a carta exigida" do
      inscricao = inscrever({ "0" => nova_carta })
      expect(inscricao.filled_form.is_filled).to be(true)
      expect(cartas(inscricao)).to eq(1)
    end

    it "recusa a inscricao sem a carta exigida" do
      espera_nao_enviada(inscrever({}))
      espera_recusa(:min_letters)
    end

    it "recusa a inscricao com mais cartas do que o maximo" do
      espera_nao_enviada(inscrever({ "0" => nova_carta, "1" => nova_carta("mais-uma@example.com") }))
      espera_recusa(:max_letters)
    end

    it "recusa o reenvio da inscricao que ficou abaixo do minimo, e o grava com a carta" do
      inscricao = inscrita(cartas: 0)

      reenviar(inscricao, {})
      espera_recusa(:min_letters)
      expect(dado(inscricao)).to eq("dado")

      reenviar(inscricao, { "0" => nova_carta })
      expect(dado(inscricao)).to eq("corrigido")
      expect(cartas(inscricao)).to eq(1)
    end

    it "recusa o reenvio que remove a carta exigida" do
      inscricao = inscrita(cartas: 1)

      reenviar(inscricao, { "0" => { id: inscricao.letter_requests.sole.id, _destroy: "1" } })

      espera_recusa(:min_letters)
      expect(cartas(inscricao)).to eq(1)
    end

    it "grava a troca de uma carta por outra no limite do maximo" do
      inscricao = inscrita(cartas: 1)

      reenviar(inscricao, {
        "0" => { id: inscricao.letter_requests.sole.id, _destroy: "1" }, "1" => nova_carta,
      })

      expect(inscricao.letter_requests.reload.map(&:email)).to eq(["nova-carta@example.com"])
    end
  end
end
