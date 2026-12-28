# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A gravação recusada na página do candidato devolve o que ele digitou: nos
# campos, se o formulário ainda está aberto para ele, ou como texto para copiar,
# junto do motivo. Nada do que volta é gravado, nem na sessão. O que é recusado
# está em apply_phase_forms_spec.rb; a edição interna, em
# admission_application_refused_form_spec.rb.
RSpec.describe "O que volta do envio recusado na página do candidato", type: :request do
  field = Admissions::FormField

  before(:each) do
    allow(Notifier).to receive(:send_emails)

    inscricao = create_admission_template("Inscricao", { "Dado" => field::TEXT })
    @processo = create_closed_admission_process(
      inscricao, simple_url: "volta-candidato", require_session: false, edit_date: Date.current + 5.days
    )
    @ficha = create_admission_template("Ficha", { "Conceito" => field::STRING })
    @primeira, @segunda = [1, 2].map do |ordem|
      complemento = create_admission_template("Complemento #{ordem}", {
        "Extra #{ordem}" => field::TEXT, "Anexo #{ordem}" => field::FILE
      })
      add_phase(@processo, ordem, name: "Etapa #{ordem}", candidate_form: complemento, shared_form: @ficha, candidate_can_edit: true)
    end
    @inscricao = create_application(@processo, name: "Candidata", fields: { "Dado" => "de antes" }, admission_phase: @primeira)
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
    formularios = [record["filled_form_attributes"]] +
      record.fetch("results_attributes", {}).values.map { |entrada| entrada["filled_form_attributes"] }
    formularios.compact.flat_map { |formulario| formulario["fields_attributes"].values }.each do |campo|
      novo = digitados[Admissions::FormField.find(campo["form_field_id"]).name.to_sym]
      campo.merge!(novo.is_a?(String) ? { "value" => novo } : novo) if novo
    end
    record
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
  end

  it "devolve preenchido o formulário aberto e separa o da fase que passou" do
    record = aberta("Extra 1": "extra digitado", Dado: "dado digitado")
    @inscricao.update!(admission_phase: @segunda)

    recusa(record)

    expect(digitado_no_aviso).to eq("Etapa 1 (Candidato)" => { "Extra 1" => "extra digitado" })
    devolvida = envio_de(pagina_devolvida)
    expect(devolvida["filled_form_attributes"]["fields_attributes"].values.map { |campo| campo["value"] }).to eq(["dado digitado"])
    put pagina, params: { record: devolvida }
    expect(response).to redirect_to(pagina)
    expect(@inscricao.filled_form.fields.reload.map(&:value)).to eq(["dado digitado"])
  end

  it "separa o formulário de inscrição que a fase não deixa editar, e devolve o da fase" do
    @segunda.update!(candidate_can_edit: false)
    @inscricao.update!(admission_phase: nil)
    record = aberta(Dado: "dado digitado")
    @inscricao.update!(admission_phase: @segunda)
    record.merge!(aberta("Extra 2": "extra digitado").slice("results_attributes"))

    recusa(record)

    expect(digitado_no_aviso).to eq("Candidatura" => { "Dado" => "dado digitado" })
    put pagina, params: { record: envio_de(pagina_devolvida) }
    resultado = @inscricao.results.find_by!(admission_phase: @segunda, mode: Admissions::AdmissionPhaseResult::CANDIDATE)
    expect(resultado.filled_form.to_fields_hash["Extra 2"].value).to eq("extra digitado")
  end

  it "mostra a página da inscrição, com o digitado, quando não há mais nada aberto" do
    @segunda.update!(candidate_can_edit: false, candidate_form: nil)
    @processo.update!(edit_date: Date.current - 1.day)
    record = aberta("Extra 1": "extra digitado", Dado: "dado digitado")
    @inscricao.update!(admission_phase: @segunda)

    recusa(record, motivo: "closed_process")

    expect(digitado_no_aviso).to eq(
      "Candidatura" => { "Dado" => "dado digitado" }, "Etapa 1 (Candidato)" => { "Extra 1" => "extra digitado" }
    )
    expect(pagina_devolvida.css("#main-section")).to be_present
    expect(pagina_devolvida.css("form#apply_form")).to be_empty
  end

  it "mostra o digitado quando o prazo de edição acaba com a página aberta" do
    @inscricao.update!(admission_phase: nil)
    record = aberta(Dado: "dado digitado")
    @processo.update!(edit_date: Date.current - 1.day)

    recusa(record, motivo: "closed_process")

    expect(digitado_no_aviso).to eq("Candidatura" => { "Dado" => "dado digitado" })
  end

  it "na inscrição decidida, mostra o digitado no formulário da fase" do
    record = aberta("Extra 1": "extra digitado").slice("results_attributes")
    @inscricao.update!(status: Admissions::AdmissionApplication::APPROVED)

    recusa(record)

    expect(digitado_no_aviso).to eq("Etapa 1 (Candidato)" => { "Extra 1" => "extra digitado" })
  end

  it "diz o arquivo que ia no formulário fechado e o campo a escolher de novo no aberto" do
    @inscricao.update!(admission_phase: @segunda)
    record = aberta("Anexo 2": { "file" => arquivo("segundo.pdf") })
    @inscricao.update!(admission_phase: @primeira)
    da_primeira = aberta("Anexo 1": { "file" => { "base64_contents" => Base64.strict_encode64("foto"), "filename" => "camera.jpg" } })
    @inscricao.update!(admission_phase: @segunda)
    record["results_attributes"]["9"] = da_primeira["results_attributes"].values.first

    recusa(record)

    expect(digitado_no_aviso).to eq("Etapa 1 (Candidato)" => { "Anexo 1" => "Arquivo escolhido: camera.jpg" })
    expect(arquivos_no_aviso).to eq(["Anexo 2, em Etapa 2 (Candidato)"])
    expect(response.body).not_to include("segundo.pdf")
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

        def regravar
          put pagina, params: { record: envio_de(pagina_devolvida) }
          expect(response).to redirect_to(pagina)
          Admissions::FilledFormField.find(@gravado.id).file
        end

        it "volta marcada, e o envio do que volta remove o arquivo" do
          record = aberta(Comprovante: { "remove_file" => "true" }, "Extra 1": "extra digitado")
          @inscricao.update!(admission_phase: @segunda)

          recusa(record)

          expect(marcas_de_remocao).to eq(["true"])
          expect(digitado_no_aviso).to eq("Etapa 1 (Candidato)" => { "Extra 1" => "extra digitado" })
          expect(regravar).to be_blank
        end

        it "não aparece marcada quando não foi pedida, e o arquivo continua (controle)" do
          record = aberta("Extra 1": "extra digitado")
          @inscricao.update!(admission_phase: @segunda)

          recusa(record)

          expect(marcas_de_remocao).to eq(["false"])
          expect(regravar).to be_present
        end

        it "vale no envio aceito (controle)" do
          put pagina, params: { record: aberta(Comprovante: { "remove_file" => "true" }) }

          expect(response).to redirect_to(pagina)
          expect(Admissions::FilledFormField.find(@gravado.id).file).to be_blank
        end

        it "vai para a área quando o formulário fechou" do
          record = aberta(Comprovante: { "remove_file" => "true" })
          @processo.update!(edit_date: Date.current - 1.day)
          @inscricao.update!(admission_phase: nil)

          recusa(record, motivo: "closed_process")

          expect(digitado_no_aviso).to eq("Candidatura" => { "Comprovante" => I18n.t("admissions.refused_submission.remove_file") })
        end
      end
    end

    it "não vai para a área quando não há arquivo gravado" do
      record = aberta("Anexo 1": { "remove_file" => "true" })
      @inscricao.update!(admission_phase: @segunda)

      recusa(record)

      expect(aviso).to be_nil
    end

    it "em formulário que ele não vê, volta sem rótulo, igual exista ou não" do
      oculto = create_admission_template("Oculto", { "Laudo" => field::FILE })
      @primeira.update!(shared_form: oculto)
      resultado = create_phase_result(@inscricao, @primeira, Admissions::AdmissionPhaseResult::SHARED,
        fields: { "Laudo" => { file: Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/user.png")) } })
      campo = resultado.filled_form.fields.first

      areas = [0, 1000].map do |salto|
        recusa({ "results_attributes" => { "0" => { "id" => resultado.id + salto, "filled_form_attributes" => {
          "fields_attributes" => { "0" => { "id" => campo.id + salto, "form_field_id" => campo.form_field_id, "remove_file" => "true" } }
        } } } })
        expect(sem_rotulo_no_aviso).to eq([I18n.t("admissions.refused_submission.remove_file")])
        expect(response.body).not_to include("Laudo", "user.png")
        aviso.to_html
      end
      expect(areas.uniq.size).to eq(1)
    end
  end

  it "devolve o pedido de carta digitado, sem linha em branco a mais" do
    @processo.update!(min_letters: 0, max_letters: 3,
      letter_template: create_admission_template("Carta", { "Opiniao" => field::TEXT }, template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER))
    record = aberta("Extra 1": "extra digitado").merge("letter_requests_attributes" => {
      "0" => { "name" => "Rec digitado", "email" => "rec@example.com", "telephone" => "2199" },
      "1" => { "name" => "Outro digitado", "email" => "outro@example.com" },
    })
    @inscricao.update!(admission_phase: @segunda)
    @processo.update!(min_letters: 2)

    recusa(record)

    expect(pagina_devolvida.css(".letter_request input[name$='[name]']").map { |campo| campo["value"] }).to eq(["Rec digitado", "Outro digitado"])
    put pagina, params: { record: envio_de(pagina_devolvida) }
    expect(@inscricao.letter_requests.reload.map(&:email)).to eq(["rec@example.com", "outro@example.com"])
  end

  it "o e-mail digitado volta no campo, e a troca só é pedida quando o envio grava" do
    @processo.form_template.fields.first.update!(field_type: field::STRING, sync: field::SYNC_EMAIL)
    record = aberta(Dado: "digitado@example.com", "Extra 1": "extra digitado")
    @inscricao.update!(admission_phase: @segunda)

    recusa(record)

    expect(envio_de(pagina_devolvida)["filled_form_attributes"]["fields_attributes"].values.first["value"]).to eq("digitado@example.com")
    expect(@inscricao.reload.pending_email).to be_nil
  end

  describe "o formulário que o candidato não vê" do
    def forjado(resultado, valor)
      campo = resultado.filled_form.fields.first
      { "results_attributes" => { "0" => { "id" => resultado.id, "filled_form_attributes" => {
        "fields_attributes" => { "0" => { "id" => campo.id, "form_field_id" => campo.form_field_id, "value" => valor } }
      } } } }
    end

    it "volta sem rótulo, igual exista ou não e seja ou não o valor gravado" do
      resultado = create_phase_result(@inscricao, @primeira, Admissions::AdmissionPhaseResult::SHARED, fields: { "Conceito" => "valor-1" })
      envios = [forjado(resultado, "valor-1"), forjado(resultado, "valor-2"),
        forjado(resultado, "valor-3").deep_merge("results_attributes" => { "0" => { "id" => resultado.id + 1000 } })]

      areas = envios.map do |record|
        recusa(record)
        expect(sem_rotulo_no_aviso.size).to eq(1)
        expect(aviso.text).not_to include("Conceito", "Etapa", "comitê", "Compartilhad")
        aviso.to_html.sub(/valor-\d/, "VALOR")
      end
      expect(areas.uniq.size).to eq(1)
    end

    it "volta sem rótulo o de fase que a inscrição não alcançou" do
      campo = @segunda.candidate_form.fields.first
      recusa({ "results_attributes" => { "0" => {
        "admission_phase_id" => @segunda.id, "mode" => Admissions::AdmissionPhaseResult::CANDIDATE,
        "filled_form_attributes" => { "fields_attributes" => { "0" => { "form_field_id" => campo.id, "value" => "palpite" } } },
      } } })

      expect(sem_rotulo_no_aviso).to eq(["palpite"])
      expect(response.body).not_to include("Extra 2", "Etapa 2")
    end

    it "controle: o que a fase deixa ver volta com o rótulo" do
      @primeira.update!(candidate_can_see_shared: true)
      resultado = create_phase_result(@inscricao, @primeira, Admissions::AdmissionPhaseResult::SHARED, fields: { "Conceito" => "valor-1" })

      recusa(forjado(resultado, "valor-2"))

      expect(digitado_no_aviso.values).to eq([{ "Conceito" => "valor-2" }])
    end

    it "não estoura com o que não tem o formato da página" do
      base = { "admission_phase_id" => @segunda.id.to_s, "mode" => Admissions::AdmissionPhaseResult::CANDIDATE }
      [[{ "enable_submission" => "1" }], { "fields_attributes" => ["texto"] }, { "fields_attributes" => { "0" => { "file" => "texto" } } }].each do |formulario|
        recusa({ "results_attributes" => { "0" => base.merge("filled_form_attributes" => formulario) } })
      end
    end
  end

  [
    "<script>alert(1)</script>", "<img src=x onerror=alert(1)>", %q("aspas" e 'apóstrofos'), "&lt;b&gt;", "</dd></div><b>fora</b>",
  ].each do |texto|
    it "mostra como foi digitado: #{texto}" do
      record = aberta("Extra 1": texto, Dado: texto)
      @inscricao.update!(admission_phase: @segunda)

      recusa(record)

      expect(digitado_no_aviso).to eq("Etapa 1 (Candidato)" => { "Extra 1" => texto })
      expect(aviso.css("script, img, b")).to be_empty
      expect(envio_de(pagina_devolvida)["filled_form_attributes"]["fields_attributes"].values.first["value"]).to eq(texto)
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
