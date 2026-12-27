# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O processo seletivo define o mínimo e o máximo de cartas, e a quantidade é
# validada em todo save da candidatura (number_of_letters_in_filled_form), não
# só quando a lista de pedidos muda. A candidatura enviada antes de o edital
# mudar o mínimo não recebe parecer, nem é cancelada, reprovada ou consolidada,
# operações que não mexem nas cartas. E a contagem inclui o pedido marcado para
# sair neste mesmo save.
RSpec.describe "Quantidade de cartas nas operacoes da equipe", type: :request do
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

    it "recebe o parecer do membro da comissao", pending: "issue #809" do
      sign_in @membro

      dar_parecer(@sem_carta)

      expect(pareceres_gravados(@sem_carta)).to eq(1)
    end

    it "e cancelada pela lista", pending: "issue #809" do
      sign_in @administrador

      put cancel_admission_application_path(@sem_carta)

      expect(@sem_carta.reload.status).to eq(Admissions::AdmissionApplication::CANCELED)
    end

    em_lote.each do |escolha, situacao|
      it "fica #{situacao} pela consolidacao", pending: "issue #809" do
        sign_in @administrador

        consolidar(escolha)

        expect(@sem_carta.reload.status).to eq(situacao)
      end
    end

    # O que acontece com a que não tem a carta é decisão do conserto; aqui só se
    # cobra que ela não pare as demais no meio.
    it "nao impede a outra de avancar de fase", pending: "issue #809" do
      sign_in @administrador

      consolidar("consolidate")

      expect(@com_carta.reload.admission_phase).to eq(@seguinte)
    end
  end

  describe "remocao de carta pela edicao total" do
    before(:each) { sign_in @administrador }

    # Controle do cenário.
    it "remove a carta quando a quantidade continua dentro dos limites" do
      pedir_carta(@com_carta, "outro@example.com")

      remover_uma_carta(@com_carta)

      expect(cartas(@com_carta)).to eq(1)
    end

    it "remove a carta que passa do maximo", pending: "issue #809" do
      pedir_carta(@com_carta, "outro@example.com")
      @processo.update!(max_letters: 1)

      remover_uma_carta(@com_carta)

      expect(cartas(@com_carta)).to eq(1)
    end

    it "recusa remover a carta que deixa a candidatura abaixo do minimo",
      pending: "issue #809" do
      exigir_uma_carta

      remover_uma_carta(@com_carta)

      expect(cartas(@com_carta)).to eq(1)
    end
  end
end
