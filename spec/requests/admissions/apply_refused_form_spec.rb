# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A gravação recusada na página do candidato devolve o que ele digitou como
# texto para copiar, junto do motivo, na página da inscrição. Nada do que volta
# é gravado, nem na sessão. O que é recusado está em apply_during_phases_spec.rb;
# a edição interna, em admission_application_refused_form_spec.rb.
RSpec.describe "O que volta do envio recusado na página do candidato", type: :request do
  field = Admissions::FormField

  before(:each) do
    allow(Notifier).to receive(:send_emails)

    inscricao = create_admission_template("Inscricao", { "Dado" => field::TEXT, "Anexo" => field::FILE })
    @processo = create_closed_admission_process(
      inscricao, simple_url: "volta-candidato", edit_date: Date.current + 5.days
    )
    @fase = add_phase(@processo, 1, name: "Etapa 1", candidate_can_edit: false)
    @inscricao = create_application(@processo, name: "Candidata", fields: { "Dado" => "de antes" })
    enter_application(@inscricao)
  end

  def pagina
    admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token)
  end

  # O que o navegador manda da página aberta agora, com os valores digitados,
  # por nome do campo.
  def aberta(**digitados)
    get edit_admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token)
    expect(response).to have_http_status(:ok)
    record = envio_de(Nokogiri::HTML(response.body))
    record["filled_form_attributes"]["fields_attributes"].each_value do |campo|
      novo = digitados[Admissions::FormField.find(campo["form_field_id"]).name.to_sym]
      campo.merge!(novo.is_a?(String) ? { "value" => novo } : novo) if novo
    end
    record
  end

  # A inscrição entra na fase que não deixa o candidato editar.
  def passar_de_fase
    @inscricao.update!(admission_phase: @fase)
  end

  def arquivo(nome)
    Rack::Test::UploadedFile.new(StringIO.new("conteudo"), "application/pdf", original_filename: nome)
  end

  def recusa(record, motivo: "closed_form")
    antes = linhas_da_selecao
    put pagina, params: { record: record }
    expect(linhas_da_selecao).to eq(antes)
    expect(Notifier).not_to have_received(:send_emails)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("errors.admissions.#{motivo}"))
    expect(session.to_h.to_s).not_to include("digitado")
    expect(pagina_devolvida.css("#main-section")).to be_present
    expect(pagina_devolvida.css("form#apply_form")).to be_empty
  end

  it "mostra o digitado quando a inscrição passa a uma fase que não deixa editar" do
    record = aberta(Dado: "dado digitado")
    passar_de_fase

    recusa(record)

    expect(digitado_no_aviso).to eq("Candidatura" => { "Dado" => "dado digitado" })
  end

  it "mostra o digitado quando o prazo de edição acaba com a página aberta" do
    record = aberta(Dado: "dado digitado")
    @processo.update!(edit_date: Date.current - 1.day)

    recusa(record, motivo: "closed_process")

    expect(digitado_no_aviso).to eq("Candidatura" => { "Dado" => "dado digitado" })
  end

  # A página de uma fase aberta antes de o candidato deixar de ter formulário
  # nela, ou um envio forjado: nada do que veio é da inscrição. O digitado volta
  # sem dizer de que formulário ou campo é.
  describe "o envio só com formulário de fase" do
    before(:each) do
      ficha = create_admission_template("Ficha", { "Conceito" => field::STRING })
      @fase.update!(shared_form: ficha)
      passar_de_fase
      resultado = create_phase_result(@inscricao, @fase, Admissions::AdmissionPhaseResult::SHARED, fields: { "Conceito" => "da comissão" })
      campo = resultado.filled_form.fields.first
      @so_da_fase = { "results_attributes" => { "0" => { "id" => resultado.id, "filled_form_attributes" => {
        "fields_attributes" => { "0" => { "id" => campo.id, "form_field_id" => campo.form_field_id, "value" => "texto digitado" } }
      } } } }
    end

    def recusa_e_devolve(**motivo)
      recusa(@so_da_fase, **motivo)
      expect(sem_rotulo_no_aviso).to eq(["texto digitado"])
      expect(aviso.text).not_to include("Conceito", "Etapa 1", "Compartilhad")
    end

    it "é recusado na fase que não o deixa editar a inscrição" do
      recusa_e_devolve
    end

    it "é recusado também com o formulário de inscrição aberto" do
      @fase.update!(candidate_can_edit: true)

      recusa_e_devolve
    end

    it "devolve o digitado quando o prazo de edição acabou" do
      @processo.update!(edit_date: Date.current - 1.day)

      recusa_e_devolve(motivo: "closed_process")
    end
  end

  # Nenhum campo do que a página manda: antes dos parâmetros permitidos parece um
  # formulário, e depois deles não resta nada a gravar.
  { "formulário" => { "filled_form_attributes" => { "foo" => "1" } },
    "conjunto de cartas" => { "letter_requests_attributes" => { "foo" => "1" } } }.each do |nome, record|
    it "recusa o #{nome} sem campo conhecido, na fase que não deixa editar" do
      passar_de_fase

      recusa(record)

      expect(aviso).to be_nil
    end
  end

  it "não mostra a área quando nada foi digitado" do
    record = aberta
    passar_de_fase

    recusa(record)

    expect(aviso).to be_nil
  end

  { "por escolha" => ->(spec) { spec.arquivo("segundo.pdf") },
    "pela câmera" => ->(_) { { "base64_contents" => Base64.strict_encode64("foto"), "filename" => "segundo.pdf" } } }.each do |modo, enviado|
    it "diz o nome do arquivo mandado #{modo}" do
      record = aberta(Anexo: { "file" => enviado.call(self) })
      passar_de_fase

      recusa(record)

      expect(digitado_no_aviso).to eq("Candidatura" => { "Anexo" => "Arquivo escolhido: segundo.pdf" })
    end
  end

  describe "a remoção do arquivo gravado" do
    { "de arquivo" => { field_type: field::FILE },
      "de foto" => { field_type: field::STUDENT_FIELD, configuration: JSON.dump(field: "photo") } }.each do |tipo, atributos|
      describe "no campo #{tipo}" do
        before(:each) do
          comprovante = @processo.form_template.fields.create!({ name: "Comprovante", order: 9, configuration: "{}" }.merge(atributos))
          @gravado = @inscricao.filled_form.fields.create!(form_field: comprovante,
            file: Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/user.png")))
        end

        it "vale no envio aceito (controle)" do
          put pagina, params: { record: aberta(Comprovante: { "remove_file" => "true" }) }

          expect(response).to redirect_to(pagina)
          expect(Admissions::FilledFormField.find(@gravado.id).file).to be_blank
        end

        it "vai para a área quando o formulário fechou, e o arquivo continua" do
          record = aberta(Comprovante: { "remove_file" => "true" })
          passar_de_fase

          recusa(record)

          expect(digitado_no_aviso).to eq("Candidatura" => { "Comprovante" => I18n.t("admissions.refused_submission.remove_file") })
          expect(Admissions::FilledFormField.find(@gravado.id).file).to be_present
        end
      end
    end

    it "não vai para a área quando não há arquivo gravado" do
      record = aberta(Anexo: { "remove_file" => "true" })
      passar_de_fase

      recusa(record)

      expect(aviso).to be_nil
    end
  end

  it "mostra o pedido de carta digitado" do
    @processo.update!(min_letters: 0, max_letters: 3,
      letter_template: create_admission_template("Carta", { "Opiniao" => field::TEXT }, template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER))
    record = aberta.merge("letter_requests_attributes" => {
      "0" => { "name" => "Rec digitado", "email" => "rec@example.com", "telephone" => "2199" },
    })
    passar_de_fase

    recusa(record)

    expect(digitado_no_aviso).to eq(Admissions::LetterRequest.model_name.human => {
      Admissions::LetterRequest.human_attribute_name(:name) => "Rec digitado",
      Admissions::LetterRequest.human_attribute_name(:email) => "rec@example.com",
      Admissions::LetterRequest.human_attribute_name(:telephone) => "2199",
    })
  end

  it "mostra o e-mail digitado, sem pedir a troca" do
    @processo.form_template.fields.find_by!(name: "Dado").update!(field_type: field::STRING, sync: field::SYNC_EMAIL)
    record = aberta(Dado: "digitado@example.com")
    passar_de_fase

    recusa(record)

    expect(digitado_no_aviso).to eq("Candidatura" => { "Dado" => "digitado@example.com" })
    expect(@inscricao.reload.pending_email).to be_nil
  end

  # O formulário de fase é da comissão: o que o envio traz dele volta como veio,
  # e a resposta não diz se ele existe nem o que tem.
  it "devolve sem rótulo, e sem revelar nada, o formulário de fase citado no envio" do
    ficha = create_admission_template("Ficha", { "Conceito" => field::STRING })
    @fase.update!(shared_form: ficha)
    passar_de_fase
    resultado = create_phase_result(@inscricao, @fase, Admissions::AdmissionPhaseResult::SHARED, fields: { "Conceito" => "valor-1" })
    campo = resultado.filled_form.fields.first

    areas = [0, 1000].map do |salto|
      recusa({
        "name" => "Outro nome", "filled_form_attributes" => { "enable_submission" => "1" },
        "results_attributes" => { "0" => { "id" => resultado.id + salto, "filled_form_attributes" => {
          "fields_attributes" => { "0" => { "id" => campo.id, "form_field_id" => campo.form_field_id, "value" => "palpite" } }
        } } }
      })
      expect(sem_rotulo_no_aviso).to eq(["palpite"])
      expect(response.body).not_to include("Conceito", "valor-1")
      aviso.to_s
    end
    expect(areas.uniq.size).to eq(1)
  end

  it "não estoura com o que não tem o formato da página" do
    passar_de_fase
    [[{ "enable_submission" => "1" }], { "fields_attributes" => ["texto"] }, { "fields_attributes" => { "0" => { "file" => "texto" } } }].each do |formulario|
      put pagina, params: { record: { "letter_requests_attributes" => { "0" => { "name" => "x" } }, "filled_form_attributes" => formulario } }
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(I18n.t("errors.admissions.closed_form"))
    end
  end

  [
    "<script>alert(1)</script>", "<img src=x onerror=alert(1)>", %q("aspas" e 'apóstrofos'), "&lt;b&gt;", "</dd></div><b>fora</b>",
  ].each do |texto|
    it "mostra como foi digitado: #{texto}" do
      record = aberta(Dado: texto)
      passar_de_fase

      recusa(record)

      expect(digitado_no_aviso).to eq("Candidatura" => { "Dado" => texto })
      expect(aviso.css("script, img, b")).to be_empty
      expect(response.body).not_to include("<img src=x", "<script>alert(1)")
    end
  end

  it "não mostra a área quando a validação comum recusa, que já devolve o digitado" do
    allow(ExceptionNotifier).to receive(:notify_exception)
    @processo.form_template.fields.create!(name: "Obrigatorio", order: 9, field_type: field::STRING, configuration: JSON.dump(required: true))

    put pagina, params: { record: aberta(Dado: "dado digitado") }

    expect(response).to have_http_status(:ok)
    expect(aviso).to be_nil
    expect(response.body).to include("dado digitado")
  end
end
