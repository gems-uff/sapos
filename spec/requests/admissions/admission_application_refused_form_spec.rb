# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A gravação recusada devolve o que a pessoa digitou. Os formulários abertos
# para ela voltam preenchidos com o enviado, prontos para gravar; o resto
# aparece junto do motivo, como texto para copiar, com o nome do formulário e
# do campo quando ela os lê. Nada do que volta é gravado. O que é recusado, e
# de quem, está em admission_application_phase_forms_spec.rb.
RSpec.describe "O que volta da edição recusada da candidatura", type: :request do
  field = Admissions::FormField

  before(:each) do
    allow(Notifier).to receive(:send_emails)

    inscricao = create_admission_template("Inscricao", { "Dado" => field::STRING })
    @ficha = create_admission_template("Ficha", { "Resumo" => field::TEXT })
    @parecer = create_admission_template("Parecer", { "Nota" => field::STRING, "Motivo" => field::TEXT, "Anexo" => field::FILE })
    @complemento = create_admission_template("Complemento", { "Extra" => field::STRING })
    @processo = create_closed_admission_process(
      inscricao, simple_url: "volta-digitado", staff_can_edit: true, require_session: false
    )
    @primeira, @segunda = [1, 2].map do |ordem|
      add_phase(@processo, ordem, name: "Etapa #{ordem}", shared_form: @ficha, member_form: @parecer,
        candidate_form: @complemento, can_edit_candidate: true)
    end
    @membro = professor_user("volta-membro@ic.uff.br")
    @outro = professor_user("volta-outro@ic.uff.br")
    [@primeira, @segunda].each { |fase| add_committee(fase, [@membro, @outro]) }
    @inscricao = create_application(@processo, name: "Candidata", fields: { "Dado" => "gravado" }, admission_phase: @primeira)
    @primeira.create_pendencies_for_candidate(@inscricao)
  end

  def passar_para(fase)
    @inscricao.update!(admission_phase: fase)
    fase.create_pendencies_for_candidate(@inscricao)
  end

  def caminho
    admission_application_path(@inscricao)
  end

  def abrir(total: false)
    get edit_admission_application_path(@inscricao), params: (total ? { override: true } : {})
    expect(response).to have_http_status(:ok)
    pagina = Nokogiri::HTML(response.body)
    # Na edição total, com a caixa "Habilitar" de todos os formulários marcada.
    pagina.css("fieldset[disabled]").each { |grupo| grupo.remove_attribute("disabled") }
    pagina.css("input.filled-form-toggle").each { |caixa| caixa["checked"] = "checked" }
    envio_de(pagina)
  end

  def gravar(record, via: :html, total: false)
    marca = total ? "1" : ""
    params = { can_edit_override: marca, override: marca, record: record }
    params[:iframe] = "true" if via == :iframe
    patch caminho, xhr: via == :xhr, params: params
  end

  # Digita no campo de nome dado do formulário cuja entrada o bloco escolhe.
  def digitar(record, colecao, nome, novos, &escolha)
    entradas = colecao ? record.fetch(colecao).values : [record]
    entrada = escolha ? entradas.find(&escolha) : entradas.first
    entrada["filled_form_attributes"]["fields_attributes"].each_value do |campo|
      campo.merge!(novos) if Admissions::FormField.find(campo["form_field_id"]).name == nome
    end
    record
  end

  def da_fase(fase, **mais)
    ->(entrada) { entrada["admission_phase_id"] == fase.id.to_s && mais.all? { |chave, valor| entrada[chave.to_s] == valor.to_s } }
  end

  def arquivo(nome)
    Rack::Test::UploadedFile.new(StringIO.new("conteudo"), "application/pdf", original_filename: nome)
  end

  # O parecer digitado na página aberta na primeira fase.
  def parecer_da_primeira(**valores)
    valores.reduce(abrir) do |record, (nome, valor)|
      digitar(record, "evaluations_attributes", nome.to_s, { "value" => valor }, &da_fase(@primeira))
    end
  end

  def recusa(record, **opcoes)
    antes = linhas_da_selecao
    gravar(record, **opcoes)
    expect(linhas_da_selecao).to eq(antes)
    expect(response).to have_http_status(:ok)
  end

  describe "ao membro da comissão, depois que a candidatura passa de fase" do
    before(:each) { sign_in @membro }

    it "mostra o que ele digitou no formulário fechado, com o motivo e sem gravar" do
      aberta = parecer_da_primeira(Nota: "9,5", Motivo: "Primeira linha\r\nSegunda linha")
      passar_para(@segunda)

      recusa(aberta)

      expect(digitado_no_aviso).to eq(
        "Etapa 1 (volta-membro)" => { "Nota" => "9,5", "Motivo" => "Primeira linha\r\nSegunda linha" }
      )
      expect(aviso.text).to include(I18n.t("admissions.refused_submission.not_saved"))
      expect(aviso.ancestors(".messages-container")).to be_present
      expect(pagina_devolvida.at_css(".messages-container").text).to include(
        I18n.t("activerecord.errors.models.admissions/admission_application.update_closed_form")
      )
    end

    it "põe na área só o que difere do gravado" do
      passar_para(@primeira)
      gravar(parecer_da_primeira(Nota: "7", Motivo: "Mesmo motivo"))
      expect(response).to have_http_status(:redirect)
      aberta = parecer_da_primeira(Nota: "8")
      passar_para(@segunda)

      recusa(aberta)

      expect(digitado_no_aviso).to eq("Etapa 1 (volta-membro)" => { "Nota" => "8" })
    end

    it "diz que o campo ficou em branco quando o envio apaga o que está gravado" do
      gravar(parecer_da_primeira(Nota: "7"))
      aberta = parecer_da_primeira(Nota: "")
      passar_para(@segunda)

      recusa(aberta)

      expect(digitado_no_aviso).to eq("Etapa 1 (volta-membro)" => { "Nota" => I18n.t("admissions.refused_submission.blank") })
    end

    it "não mostra a área quando o envio só repete o gravado" do
      aberta = abrir
      passar_para(@segunda)

      recusa(aberta)

      expect(aviso).to be_nil
    end

    it "devolve preenchido o formulário que continua aberto, e o envio dele grava" do
      aberta = digitar(parecer_da_primeira(Nota: "9"), nil, "Dado", { "value" => "digitado" })
      passar_para(@segunda)

      recusa(aberta)

      devolvida = envio_de(pagina_devolvida)
      expect(devolvida["filled_form_attributes"]["fields_attributes"].values.map { |campo| campo["value"] }).to eq(["digitado"])
      expect(digitado_no_aviso.keys).to eq(["Etapa 1 (volta-membro)"])
      gravar(devolvida)
      expect(response).to have_http_status(:redirect)
      expect(@inscricao.filled_form.fields.reload.map(&:value)).to eq(["digitado"])
    end

    it "devolve preenchido o parecer da fase em curso quando o fechado é outro formulário" do
      passar_para(@segunda)
      aberta = digitar(abrir, "evaluations_attributes", "Nota", { "value" => "8" }, &da_fase(@segunda))
      digitar(aberta, nil, "Dado", { "value" => "digitado" })
      @segunda.update!(can_edit_candidate: false)

      recusa(aberta)

      expect(digitado_no_aviso).to eq("Candidatura" => { "Dado" => "digitado" })
      gravar(envio_de(pagina_devolvida))
      parecer = @inscricao.evaluations.find_by!(admission_phase: @segunda, user: @membro)
      expect(parecer.filled_form.to_fields_hash["Nota"].value).to eq("8")
      expect(parecer.filled_form.fields.count).to eq(3)
    end

    # As linhas dos formulários nasceram, em branco, depois de a página abrir:
    # o que volta preenche essas linhas, e não cria outras.
    it "não duplica campo quando a linha do formulário nasceu depois de a página abrir" do
      passar_para(@segunda)
      aberta = digitar(abrir, "evaluations_attributes", "Nota", { "value" => "8" }, &da_fase(@segunda))
      sign_in @outro
      gravar(abrir)
      sign_in @membro
      @segunda.update!(can_edit_candidate: false)

      recusa(aberta)
      gravar(envio_de(pagina_devolvida))

      parecer = @inscricao.evaluations.find_by!(admission_phase: @segunda, user: @membro)
      expect(parecer.filled_form.fields.count).to eq(3)
      expect(parecer.filled_form.to_fields_hash["Nota"].value).to eq("8")
    end

    it "por xhr, a edição trocada na lista traz a área e os campos preenchidos" do
      aberta = digitar(parecer_da_primeira(Nota: "9"), nil, "Dado", { "value" => "digitado" })
      passar_para(@segunda)

      recusa(aberta, via: :xhr)

      expect(digitado_no_aviso).to eq("Etapa 1 (volta-membro)" => { "Nota" => "9" })
      expect(envio_de(pagina_devolvida)["filled_form_attributes"]["fields_attributes"].values.first["value"]).to eq("digitado")
    end

    it "pelo iframe da lista, a resposta traz a área e o digitado" do
      aberta = digitar(parecer_da_primeira(Nota: "nota digitada"), nil, "Dado", { "value" => "dado digitado" })
      passar_para(@segunda)

      recusa(aberta, via: :iframe)

      expect(response.body).to include("refused-submission", "nota digitada", "dado digitado")
    end

    it "mostra o digitado também quando a edição volta fechada" do
      aberta = digitar(parecer_da_primeira(Nota: "9"), nil, "Dado", { "value" => "digitado" })
      @inscricao.update!(status: Admissions::AdmissionApplication::APPROVED)

      recusa(aberta)

      expect(pagina_devolvida.text).to include("Acesso inválido")
      expect(digitado_no_aviso).to eq(
        "Candidatura" => { "Dado" => "digitado" }, "Etapa 1 (volta-membro)" => { "Nota" => "9" }
      )
    end

    it "mostra o digitado quando a fase não tem formulário para ele" do
      aberta = parecer_da_primeira(Nota: "9")
      @segunda.update!(shared_form: nil, member_form: nil, candidate_form: nil, can_edit_candidate: false)
      passar_para(@segunda)

      recusa(aberta)

      expect(digitado_no_aviso).to eq("Etapa 1 (volta-membro)" => { "Nota" => "9" })
      expect(pagina_devolvida.css("input[type=submit]")).to be_empty
    end

    it "mostra o digitado sem rótulo quando a fase dele foi desfeita antes de o formulário existir" do
      passar_para(@segunda)
      aberta = digitar(abrir, "evaluations_attributes", "Nota", { "value" => "nota digitada" }, &da_fase(@segunda))
      @inscricao.undo_consolidation

      recusa(aberta)

      expect(aviso.css(".refused-form")).to be_empty
      expect(sem_rotulo_no_aviso).to include("nota digitada")
      expect(aviso.text).not_to include("Etapa 2", "Nota")
    end

    it "não mostra a área na recusa por validação, que já devolve o digitado" do
      @parecer.fields.find_by!(name: "Motivo").update!(configuration: JSON.dump(required: true))

      recusa(parecer_da_primeira(Nota: "9"))

      expect(pagina_devolvida.at_css(".errorExplanation").text).to include("Motivo")
      expect(aviso).to be_nil
      expect(response.body).to include('value="9"')
    end
  end

  describe "os arquivos escolhidos" do
    before(:each) { sign_in @membro }

    it "diz o nome do arquivo que ia no formulário fechado" do
      aberta = digitar(abrir, "evaluations_attributes", "Anexo", { "file" => arquivo("parecer <b>.pdf") }, &da_fase(@primeira))
      passar_para(@segunda)

      recusa(aberta)

      expect(digitado_no_aviso).to eq("Etapa 1 (volta-membro)" => { "Anexo" => "Arquivo escolhido: parecer <b>.pdf" })
      expect(arquivos_no_aviso).to be_empty
    end

    it "diz qual campo de arquivo do formulário aberto precisa ser escolhido de novo" do
      passar_para(@segunda)
      aberta = digitar(abrir, "evaluations_attributes", "Anexo", { "file" => arquivo("parecer.pdf") }, &da_fase(@segunda))
      digitar(aberta, "evaluations_attributes", "Nota", { "value" => "8" }, &da_fase(@segunda))
      digitar(aberta, nil, "Dado", { "value" => "digitado" })
      @segunda.update!(can_edit_candidate: false)

      recusa(aberta)

      expect(arquivos_no_aviso).to eq(["Anexo, em Etapa 2 (volta-membro)"])
      expect(response.body).not_to match(/name="[^"]*\[file_cache\]"[^>]*value="[^"]+"/)
      expect(response.body.scan("parecer.pdf")).to be_empty
    end

    it "o arquivo gravado continua na página quando o envio trazia outro" do
      gravar(digitar(abrir, "evaluations_attributes", "Anexo", { "file" => arquivo("gravado.pdf") }, &da_fase(@primeira)))
      campo = @inscricao.evaluations.find_by!(user: @membro).filled_form.to_fields_hash["Anexo"]
      identificador = campo.file.identifier
      @segunda.update!(can_edit_candidate: false)

      aberta = digitar(abrir, "evaluations_attributes", "Anexo", { "file" => arquivo("outro.pdf") }, &da_fase(@primeira))
      digitar(aberta, nil, "Dado", { "value" => "digitado" })
      @primeira.update!(can_edit_candidate: false)
      recusa(aberta)

      expect(pagina_devolvida.css("a[href*='#{campo.file.medium_hash}']")).to be_present
      expect(campo.reload.file.identifier).to eq(identificador)
    end

    describe "e a remoção do arquivo gravado" do
      before(:each) do
        @gestor = create_confirmed_user([FactoryBot.create(:role_administrador)], "volta-gestor@ic.uff.br", "Gestor")
        gravar(digitar(abrir, "evaluations_attributes", "Anexo", { "file" => arquivo("gravado.pdf") }, &da_fase(@primeira)))
        expect(anexo).to be_present
      end

      def anexo
        @inscricao.evaluations.find_by!(admission_phase: @primeira, user: @membro).filled_form.to_fields_hash["Anexo"].file
      end

      # A página com a remoção pedida, ou não, e algo digitado no formulário de
      # inscrição, que fecha em seguida.
      def aberta_que_fecha(mudanca)
        aberta = digitar(abrir, "evaluations_attributes", "Anexo", mudanca, &da_fase(@primeira))
        digitar(aberta, nil, "Dado", { "value" => "digitado" })
        @primeira.update!(can_edit_candidate: false)
        aberta
      end

      %i[html xhr].each do |via|
        it "por #{via}, volta marcada no formulário aberto, e o envio do que volta remove o arquivo" do
          recusa(aberta_que_fecha({ "remove_file" => "true" }), via: via)

          expect(marcas_de_remocao).to eq(["true"])
          expect(digitado_no_aviso).to eq("Candidatura" => { "Dado" => "digitado" })
          gravar(envio_de(pagina_devolvida))
          expect(response).to have_http_status(:redirect)
          expect(anexo).to be_blank
        end
      end

      it "não aparece marcada quando não foi pedida, e o arquivo continua (controle)" do
        recusa(aberta_que_fecha({}))

        expect(marcas_de_remocao).to eq(["false"])
        gravar(envio_de(pagina_devolvida))
        expect(response).to have_http_status(:redirect)
        expect(anexo).to be_present
      end

      it "vale no envio aceito (controle)" do
        gravar(digitar(abrir, "evaluations_attributes", "Anexo", { "remove_file" => "true" }, &da_fase(@primeira)))

        expect(response).to have_http_status(:redirect)
        expect(anexo).to be_blank
      end

      it "vai para a área quando o formulário fechou" do
        aberta = digitar(abrir, "evaluations_attributes", "Anexo", { "remove_file" => "true" }, &da_fase(@primeira))
        passar_para(@segunda)

        recusa(aberta)

        expect(digitado_no_aviso).to eq("Etapa 1 (volta-membro)" => { "Anexo" => I18n.t("admissions.refused_submission.remove_file") })
        expect(anexo).to be_present
      end

      it "na edição total, volta marcada no formulário habilitado" do
        sign_in @gestor
        passar_para(@segunda)
        aberta = digitar(abrir(total: true), "evaluations_attributes", "Anexo", { "remove_file" => "true" }, &da_fase(@primeira, user_id: @membro.id))
        @inscricao.undo_consolidation

        recusa(aberta, total: true)

        expect(marcas_de_remocao).to eq(["true"])
        gravar(envio_de(pagina_devolvida), total: true)
        expect(response).to have_http_status(:redirect)
        expect(anexo).to be_blank
      end
    end
  end

  describe "a quem tem a edição total" do
    %i[role_administrador role_coordenacao role_secretaria].each do |papel|
      it "#{papel}: devolve os formulários abertos e habilitados, e separa o da fase desfeita" do
        sign_in create_confirmed_user([FactoryBot.create(papel)], "volta-gestor@ic.uff.br", "Gestor")
        passar_para(@segunda)
        aberta = digitar(abrir(total: true), "evaluations_attributes", "Nota", { "value" => "da segunda" }, &da_fase(@segunda, user_id: @outro.id))
        digitar(aberta, "evaluations_attributes", "Nota", { "value" => "da primeira" }, &da_fase(@primeira, user_id: @outro.id))
        digitar(aberta, "results_attributes", "Extra", { "value" => "extra da segunda" },
          &da_fase(@segunda, mode: Admissions::AdmissionPhaseResult::CANDIDATE))
        @inscricao.undo_consolidation

        recusa(aberta.merge("name" => "Outro nome"), total: true)

        expect(digitado_no_aviso).to eq(
          "Etapa 2 (volta-outro)" => { "Nota" => "da segunda" }, "Etapa 2 (Candidato)" => { "Extra" => "extra da segunda" }
        )
        devolvida = envio_de(pagina_devolvida)
        expect(devolvida["name"]).to eq("Outro nome")
        gravar(devolvida, total: true)
        expect(response).to have_http_status(:redirect)
        expect(@inscricao.reload.name).to eq("Outro nome")
        parecer = @inscricao.evaluations.find_by!(admission_phase: @primeira, user: @outro)
        expect(parecer.filled_form.to_fields_hash["Nota"].value).to eq("da primeira")
      end
    end

    it "o formulário que não foi habilitado volta desligado" do
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "volta-gestor@ic.uff.br", "Gestor")
      passar_para(@segunda)
      aberta = abrir(total: true)
      aberta["filled_form_attributes"] = { "id" => @inscricao.filled_form.id.to_s, "enable_submission" => "0" }
      @inscricao.undo_consolidation

      recusa(aberta, total: true)

      caixas = pagina_devolvida.css("input.filled-form-toggle").map { |caixa| [caixa["name"][/\Arecord\[(\w+)\]/, 1], caixa["checked"].present?] }
      expect(caixas).to include(["filled_form_attributes", false], ["results_attributes", true])
    end

    it "o ranking, que a página lê do banco, volta na área" do
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "volta-gestor@ic.uff.br", "Gestor")
      config = FactoryBot.create(:ranking_config, name: "Ranking geral")
      FactoryBot.create(:form_field, form_template: config.form_template, name: "Observacao", field_type: field::STRING, configuration: "{}")
      FactoryBot.create(:admission_process_ranking, admission_process: @processo, ranking_config: config, order: 1)
      ranking = Admissions::AdmissionRankingResult.create!(admission_application: @inscricao, ranking_config: config)
      ranking.filled_form.update!(is_filled: true)
      passar_para(@segunda)
      aberta = digitar(abrir(total: true), "rankings_attributes", "Observacao", { "value" => "digitado" })
      @inscricao.undo_consolidation

      recusa(aberta, total: true)

      expect(digitado_no_aviso).to include("Ranking geral" => { "Observacao" => "digitado" })
    end
  end

  # Todos os tipos de campo, no formulário de inscrição, que continua aberto; a
  # recusa vem do parecer da fase que passou.
  describe "cada tipo de campo" do
    aluno = ->(campo, **mais) { { field_type: field::STUDENT_FIELD, configuration: { field: campo }.merge(mais) } }
    tipos = {
      "Texto curto" => [{ field_type: field::STRING, configuration: { default: "padrao" } }, "curto"],
      "Texto longo" => [field::TEXT, "linha 1\r\nlinha 2"],
      "Numero" => [field::NUMBER, "7.5"],
      "Data" => [field::DATE, "01/02/2020"],
      "Lista" => [{ field_type: field::SELECT, configuration: { values: %w[A B] } }, "B"],
      "Lista com padrao" => [{ field_type: field::SELECT, configuration: { values: %w[A B], default: "A", default_check: true } }, "B"],
      "Escolha" => [{ field_type: field::RADIO, configuration: { values: %w[A B] } }, "B"],
      "Escolha com padrao" => [{ field_type: field::RADIO, configuration: { values: %w[A B], default: "A" } }, "B"],
      "Caixas" => [{ field_type: field::COLLECTION_CHECKBOX, configuration: { values: %w[A B C], default_values: ["C"] } }, %w[A B]],
      "Caixa unica" => [field::SINGLE_CHECKBOX, "1"],
      "Grupo" => [field::GROUP, nil],
      "Explicacao" => [{ field_type: field::HTML, configuration: { html: "<p>Leia</p>" } }, nil],
      "Cidade" => [field::CITY, "Niterói <$> RJ <$> Brasil"],
      "Endereco" => [field::RESIDENCY, "Rua A <$> 10"],
      "Aluno CPF" => [aluno.call("cpf"), "123.456.789-09"],
      "Aluno nascimento" => [aluno.call("birthdate"), "10/05/1998"],
      "Aluno naturalidade" => [aluno.call("special_birth_city"), "Niterói <$> RJ <$> Brasil"],
      "Aluno endereco" => [aluno.call("special_address"), "Rua B <$> 20"],
      "Formacao" => [{ field_type: field::SCHOLARITY, configuration: { values: %w[Mestrado Graduação], statuses: %w[Completo Incompleto] } },
        [{ level: "Graduação", status: "Incompleto", institution: "UFF", course: "Física", location: "Niterói, RJ",
           grade: "8", grade_interval: "[0, 10]", start_date: "01/03/2015", end_date: "10/12/2019" }]],
      "Aluno formacao" => [aluno.call("special_majors", values: %w[Mestrado Graduação], statuses: %w[Completo Incompleto]),
        [{ level: "Mestrado", status: "Completo", institution: "UFRJ", course: "Letras", location: "Rio, RJ",
           grade: "9", grade_interval: "[0, 10]", start_date: "01/03/2020", end_date: "10/12/2021" }]],
    }

    before(:each) do
      template = create_admission_template("Completo", tipos.transform_values(&:first))
      @processo.update!(form_template: template)
      @inscricao.filled_form.update!(form_template: template)
      @inscricao.filled_form.fields.destroy_all
      @inscricao = Admissions::AdmissionApplication.find(@inscricao.id)
      sign_in @membro
    end

    # O envio com um valor em cada campo, na ordem do modelo.
    def preenchido(tipos)
      { "id" => @inscricao.filled_form.id.to_s, "enable_submission" => "1",
        "fields_attributes" => @processo.form_template.fields.order(:order).each_with_index.to_h { |campo, i|
          valor = tipos.fetch(campo.name).last
          entrada = { "form_field_id" => campo.id.to_s }
          case valor
          when String then entrada["value"] = valor
          when Array
            if valor.first.is_a?(Hash)
              entrada["scholarities_attributes"] = valor.each_with_index.to_h { |linha, j| [j.to_s, linha.stringify_keys] }
            else
              entrada["list"] = [""] + valor
            end
          end
          [i.to_s, entrada]
        } }
    end

    # Os valores do formulário de inscrição que o navegador mandaria da página,
    # por nome do campo, no formato da tabela de tipos.
    def valores_da_pagina
      envio_de(pagina_devolvida)["filled_form_attributes"]["fields_attributes"].values.to_h do |entrada|
        formacoes = entrada["scholarities_attributes"]&.values&.map { |linha| linha.except("id", "_destroy").symbolize_keys }
        [Admissions::FormField.find(entrada["form_field_id"]).name, formacoes || entrada["list"]&.reject(&:blank?) || entrada["value"]]
      end
    end

    def recusa_com_parecer_fechado(formulario)
      fechado = { "admission_phase_id" => @primeira.id.to_s, "user_id" => @membro.id.to_s, "filled_form_attributes" => { "enable_submission" => "1" } }
      recusa({ "filled_form_attributes" => formulario, "evaluations_attributes" => { "0" => fechado } })
    end

    it "volta com o que foi digitado no formulário aberto, e o envio dele grava" do
      passar_para(@segunda)
      recusa_com_parecer_fechado(preenchido(tipos))

      expect(aviso).to be_nil
      expect(valores_da_pagina).to include(tipos.transform_values(&:last).compact)
      gravar(envio_de(pagina_devolvida))
      expect(response).to have_http_status(:redirect)
      gravados = @inscricao.reload.filled_form.to_fields_hash
      expect(gravados["Lista com padrao"].value).to eq("B")
      expect(gravados["Formacao"].scholarities.map(&:course)).to eq(["Física"])
      expect(gravados["Aluno formacao"].scholarities.map(&:start_date)).to eq([Date.new(2020, 3, 1)])
      expect(@inscricao.filled_form.fields.count).to eq(tipos.size)
    end

    it "volta com a formação alterada, a nova e a removida" do
      passar_para(@segunda)
      gravar({ "filled_form_attributes" => preenchido(tipos) })
      gravado = @inscricao.reload.filled_form.to_fields_hash["Formacao"]
      linha = gravado.scholarities.first
      aberta = { "id" => @inscricao.filled_form.id.to_s, "fields_attributes" => { "0" => {
        "id" => gravado.id.to_s, "form_field_id" => gravado.form_field_id.to_s,
        "scholarities_attributes" => { "0" => { "id" => linha.id.to_s, "course" => "Física Médica" }, "9" => { "course" => "Direito", "level" => "Mestrado" } },
      } } }

      recusa_com_parecer_fechado(aberta)
      expect(valores_da_pagina["Formacao"].map { |formacao| formacao[:course] }).to eq(["Física Médica", "Direito"])

      aberta["fields_attributes"]["0"]["scholarities_attributes"]["0"]["_destroy"] = "1"
      recusa_com_parecer_fechado(aberta)
      gravar(envio_de(pagina_devolvida))
      expect(gravado.reload.scholarities.map(&:course)).to eq(["Direito"])
    end

    it "aparece legível na área quando o formulário está fechado" do
      @segunda.update!(can_edit_candidate: false)
      passar_para(@segunda)
      recusa({ "filled_form_attributes" => preenchido(tipos) })

      expect(digitado_no_aviso).to eq("Candidatura" => {
        "Texto curto" => "curto", "Texto longo" => "linha 1\r\nlinha 2", "Numero" => "7.5", "Data" => "01/02/2020",
        "Lista" => "B", "Lista com padrao" => "B", "Escolha" => "B", "Escolha com padrao" => "B", "Caixas" => "A, B",
        "Caixa unica" => "Marcado", "Cidade" => "Niterói, RJ, Brasil", "Endereco" => "Rua A, 10",
        "Aluno CPF" => "123.456.789-09", "Aluno nascimento" => "10/05/1998", "Aluno naturalidade" => "Niterói, RJ, Brasil",
        "Aluno endereco" => "Rua B, 20",
        "Formacao" => "Graduação - Incompleto - UFF - Física - Niterói, RJ - 8 - [0, 10] - 01/03/2015 - 10/12/2019",
        "Aluno formacao" => "Mestrado - Completo - UFRJ - Letras - Rio, RJ - 9 - [0, 10] - 01/03/2020 - 10/12/2021",
      })
    end

    it "não aparece na área quando a página devolve o que já está gravado" do
      passar_para(@segunda)
      gravar({ "filled_form_attributes" => preenchido(tipos) })
      aberta = abrir.slice("filled_form_attributes")
      # A lista e a escolha com padrão abrem no padrão, e não no gravado.
      aberta["filled_form_attributes"]["fields_attributes"].reject! do |_, entrada|
        Admissions::FormField.find(entrada["form_field_id"]).name.end_with?("com padrao")
      end
      @segunda.update!(can_edit_candidate: false)

      recusa(aberta)

      expect(aviso).to be_nil
    end
  end

  # Com as partes em branco, o navegador manda só os separadores delas.
  it "o lugar deixado em branco não conta como digitado" do
    template = create_admission_template("Lugares", {
      "Cidade" => field::CITY, "Endereco" => field::RESIDENCY, "Formacao" => { field_type: field::SCHOLARITY, configuration: { values: %w[A], statuses: %w[B] } }, "Dado" => field::STRING
    })
    @primeira.update!(member_form: template)
    sign_in @membro
    aberta = abrir
    digitar(aberta, "evaluations_attributes", "Cidade", { "value" => " <$>  <$> " }, &da_fase(@primeira))
    digitar(aberta, "evaluations_attributes", "Endereco", { "value" => " <$> " }, &da_fase(@primeira))
    digitar(aberta, "evaluations_attributes", "Formacao",
      { "scholarities_attributes" => { "0" => { "course" => "Física", "location" => ", " }, "1" => { "course" => "", "location" => ", " } } }, &da_fase(@primeira))
    @inscricao.update!(status: Admissions::AdmissionApplication::APPROVED)

    recusa(aberta)
    expect(digitado_no_aviso).to eq("Etapa 1 (volta-membro)" => { "Formacao" => "Física" })

    @inscricao.update!(status: nil, admission_phase: nil)
    recusa(aberta)
    expect(sem_rotulo_no_aviso).to eq(["Física"])
  end

  describe "os pedidos de carta" do
    before(:each) do
      carta = create_admission_template("Carta", { "Opiniao" => field::TEXT }, template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER)
      @processo.update!(letter_template: carta, min_letters: 0, max_letters: 4)
      @pedido = FactoryBot.create(:letter_request, admission_application: @inscricao, name: "Recomendador", email: "rec@example.com",
        filled_form: Admissions::FilledForm.create!(form_template: carta, is_filled: false))
      passar_para(@segunda)
    end

    # A página da edição total, com o pedido alterado e outro acrescentado.
    def aberta_na_total
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "volta-gestor@ic.uff.br", "Gestor")
      aberta = abrir(total: true)
      pedidos = aberta["letter_requests_attributes"]
      pedidos["0"].merge!("name" => "Nome corrigido", "telephone" => "2199")
      pedidos["99"] = { "name" => "Segundo", "email" => "segundo@example.com" }
      digitar(aberta, "letter_requests_attributes", "Opiniao", { "value" => "boa" }) { |entrada| entrada.key?("filled_form_attributes") }
    end

    def nomes(pagina)
      pagina.css(".letter_request input[name$='[name]']").map { |campo| campo["value"].to_s }
    end

    it "voltam preenchidos para quem os edita, com o novo, e o envio deles grava" do
      aberta = aberta_na_total
      @inscricao.undo_consolidation

      recusa(aberta, total: true)

      pagina = pagina_devolvida
      expect(aviso).to be_nil
      expect(nomes(pagina)).to eq(["Nome corrigido", "Segundo"])
      gravar(envio_de(pagina), total: true)
      expect(response).to have_http_status(:redirect)
      expect(@inscricao.letter_requests.reload.map(&:name)).to eq(["Nome corrigido", "Segundo"])
      expect(@pedido.reload.filled_form.to_fields_hash["Opiniao"].value).to eq("boa")
    end

    it "contam para o mínimo do processo: a página não acrescenta linha em branco a mais" do
      aberta = aberta_na_total
      @processo.update!(min_letters: 3)
      @inscricao.update_columns(admission_phase_id: @primeira.id)

      recusa(aberta, total: true)

      expect(nomes(pagina_devolvida)).to eq(["Nome corrigido", "Segundo", ""])
    end

    it "aparecem na área para quem não os edita mais" do
      sign_in @membro
      aberta = abrir
      expect(aberta["letter_requests_attributes"]["0"]).not_to include("email")
      aberta["letter_requests_attributes"]["0"]["name"] = "Nome corrigido"
      @segunda.update!(can_edit_candidate: false)

      recusa(aberta)

      expect(digitado_no_aviso).to eq("Carta de Recomendador" => { "Nome do Indicado" => "Nome corrigido" })
    end
  end

  # O que chega de fora da página volta sem dizer o nome do formulário nem o do
  # campo, e a resposta é a mesma qualquer que seja o conteúdo gravado.
  describe "o envio com formulário que quem envia não vê" do
    before(:each) do
      @segredo = create_admission_template("Oculto", { "Rotulo oculto" => field::STRING })
      sign_in @membro
      passar_para(@segunda)
    end

    def entrada(objeto, valor, **mais)
      campo = objeto.filled_form.fields.first
      { id: objeto.id, filled_form_attributes: {
        id: objeto.filled_form.id, enable_submission: "1",
        fields_attributes: { "0" => { id: campo.id, form_field_id: campo.form_field_id, value: valor } },
      } }.merge(mais)
    end

    # A área mostra o valor, e a página não ganha nenhuma das palavras.
    def volta_sem_rotulo(record, valor, *palavras)
      recusa(record)
      expect(sem_rotulo_no_aviso).to eq([valor])
      expect(aviso.css(".refused-form")).to be_empty
      expect(aviso.css(".refused-files")).to be_empty
      expect(aviso.text).not_to include(*palavras)
    end

    %i[role_professor role_administrador role_coordenacao role_secretaria].each do |papel|
      it "#{papel}, da comissão: não diz o rótulo do parecer de outro membro, nem se o valor é o gravado" do
        if papel != :role_professor
          @membro = create_confirmed_user([FactoryBot.create(papel)], "volta-gestor@ic.uff.br", "Gestor")
          add_committee(@segunda, [@membro])
          sign_in @membro
        end
        @segunda.update!(member_form: @segredo)
        parecer = create_evaluation(@inscricao, @segunda, @outro, fields: { "Rotulo oculto" => "valor-1" })

        respostas = %w[valor-1 valor-2].map do |valor|
          volta_sem_rotulo({ evaluations_attributes: { "0" => entrada(parecer, valor) } }, valor, "Rotulo oculto", "volta-outro")
          aviso.to_html.sub(valor, "VALOR")
        end
        expect(respostas.uniq.size).to eq(1)
      end
    end

    it "a marca da edição total, de quem não a tem, não mostra rótulo nenhum" do
      @segunda.update!(member_form: @segredo)
      parecer = create_evaluation(@inscricao, @segunda, @outro, fields: { "Rotulo oculto" => "valor-1" })

      antes = linhas_da_selecao
      gravar({ evaluations_attributes: { "0" => entrada(parecer, "valor-1") } }, total: true)
      expect(linhas_da_selecao).to eq(antes)
      expect(sem_rotulo_no_aviso).to eq(["valor-1"])
      expect(aviso.text).not_to include("Rotulo oculto", "volta-outro", "Etapa")
    end

    it "responde igual para o parecer que existe e para o que não existe" do
      @segunda.update!(member_form: @segredo)
      parecer = create_evaluation(@inscricao, @segunda, @outro, fields: { "Rotulo oculto" => "gravado" })
      existente = { evaluations_attributes: { "0" => entrada(parecer, "palpite") } }
      inexistente = existente.deep_merge(evaluations_attributes: { "0" => { id: parecer.id + 1000 } })

      respostas = [existente, inexistente].map { |record| recusa(record) && aviso.to_html }
      expect(respostas.uniq.size).to eq(1)
    end

    it "não diz o rótulo de formulário de fase que a candidatura não alcançou" do
      terceira = add_phase(@processo, 3, name: "Etapa oculta", member_form: @segredo, shared_form: @segredo)
      campo = @segredo.fields.first

      { evaluations_attributes: { user_id: @membro.id }, results_attributes: { mode: Admissions::AdmissionPhaseResult::SHARED } }.each do |colecao, chave|
        volta_sem_rotulo({ colecao => { "0" => { admission_phase_id: terceira.id, filled_form_attributes: {
          enable_submission: "1", fields_attributes: { "0" => { form_field_id: campo.id, value: "palpite" } },
        } }.merge(chave) } }, "palpite", "Rotulo oculto", "Etapa oculta")
      end
    end

    it "com a edição fechada, só o membro da comissão da fase lê o rótulo da ficha que ainda não existe" do
      @segunda.update!(shared_form: @segredo)
      ficha = { results_attributes: { "0" => {
        admission_phase_id: @segunda.id, mode: Admissions::AdmissionPhaseResult::SHARED,
        filled_form_attributes: { enable_submission: "1", fields_attributes: { "0" => { form_field_id: @segredo.fields.first.id, value: "digitado" } } },
      } } }
      @inscricao.update!(status: Admissions::AdmissionApplication::APPROVED)

      recusa(ficha)
      expect(digitado_no_aviso.values).to eq([{ "Rotulo oculto" => "digitado" }])

      da_primeira = professor_user("volta-primeira@ic.uff.br")
      Admissions::AdmissionPendency.create!(admission_application: @inscricao, admission_phase: @primeira, user: da_primeira,
        mode: Admissions::AdmissionPendency::MEMBER, status: Admissions::AdmissionPendency::OK)
      sign_in da_primeira
      volta_sem_rotulo(ficha, "digitado", "Rotulo oculto", "Etapa 2")
    end

    it "não diz o rótulo de formulário de outra candidatura" do
      alheia = create_application(@processo, name: "Alheia", fields: { "Dado" => "x" }, admission_phase: @primeira)
      @primeira.update!(shared_form: @segredo)
      resultado = create_phase_result(alheia, @primeira, Admissions::AdmissionPhaseResult::SHARED, fields: { "Rotulo oculto" => "gravado" })

      volta_sem_rotulo({ results_attributes: { "0" => entrada(resultado, "gravado") } }, "gravado", "Rotulo oculto", "Etapa 1")
    end

    it "não diz o rótulo de campo de outro modelo, posto num formulário que ele vê" do
      record = parecer_da_segunda = digitar(abrir, "evaluations_attributes", "Nota", { "value" => "8" }, &da_fase(@segunda))
      parecer_da_segunda["results_attributes"] = {}
      record["evaluations_attributes"].values.first["admission_phase_id"] = @primeira.id.to_s
      record["evaluations_attributes"].values.first["filled_form_attributes"]["fields_attributes"]["9"] =
        { "form_field_id" => @segredo.fields.first.id.to_s, "value" => "palpite" }

      recusa(record)

      expect(digitado_no_aviso).to eq("Etapa 1 (volta-membro)" => { "Nota" => "8" })
      expect(sem_rotulo_no_aviso).to eq(["palpite"])
      expect(aviso.text).not_to include("Rotulo oculto")
    end

    it "o campo de e-mail que ele não troca volta com o gravado" do
      @processo.form_template.fields.first.update!(sync: field::SYNC_EMAIL)
      record = digitar(abrir, nil, "Dado", { "value" => "outro@example.com" })
      digitar(record, "evaluations_attributes", "Nota", { "value" => "8" }, &da_fase(@segunda))
      record["evaluations_attributes"]["9"] = { "user_id" => @membro.id.to_s, "admission_phase_id" => @primeira.id.to_s,
        "filled_form_attributes" => { "enable_submission" => "1" } }

      recusa(record)

      devolvida = envio_de(pagina_devolvida)["filled_form_attributes"]["fields_attributes"].values.first
      expect(devolvida["value"]).to eq(@inscricao.email)
    end

    it "não estoura com o que não tem o formato da página" do
      fechado = { "admission_phase_id" => @primeira.id.to_s, "user_id" => @membro.id.to_s }
      campo = { "form_field_id" => @parecer.fields.first.id.to_s }
      [
        { "enable_submission" => "1", "fields_attributes" => [campo.merge("value" => "x")] },
        { "enable_submission" => "1", "fields_attributes" => campo.merge("value" => "x") },
        { "enable_submission" => "1", "fields_attributes" => { "0" => campo.merge("value" => arquivo("x.pdf")) } },
        { "enable_submission" => "1", "fields_attributes" => { "0" => campo.merge("file" => "texto") } },
        { "enable_submission" => "1", "fields_attributes" => { "0" => campo.merge("list" => ["a", "b"]) } },
        { "enable_submission" => "1", "fields_attributes" => { "0" => campo.merge("scholarities_attributes" => { "course" => "x" }) } },
        [{ "enable_submission" => "1" }],
      ].each do |formulario|
        recusa({ evaluations_attributes: { "0" => fechado.merge("filled_form_attributes" => formulario) } })
        expect(response.body).not_to include("UploadedFile")
      end
    end

    it "o pedido de carta que não existe mais não derruba a página, e o digitado aparece" do
      record = digitar(abrir, nil, "Dado", { "value" => "digitado" })
      record["letter_requests_attributes"] = { "0" => { "id" => "99999", "name" => "Recomendador" } }
      record["evaluations_attributes"].values.first["admission_phase_id"] = @primeira.id.to_s

      recusa(record)

      expect(digitado_no_aviso).to include("Candidatura" => { "Dado" => "digitado" })
    end
  end

  describe "o texto com marcação" do
    marcacao = [
      "<script>alert(1)</script>", "<img src=x onerror=alert(1)>", %q("aspas" e 'apóstrofos'),
      "&lt;b&gt;", "</textarea></li><b>fora</b>", "`${1}`\\",
    ]

    before(:each) { sign_in @membro }

    { "no formulário fechado" => false, "sem rótulo, na fase desfeita" => true }.each do |onde, desfeita|
      it "aparece como foi digitado #{onde}, em todos os caminhos" do
        passar_para(@segunda) if desfeita
        fase = desfeita ? @segunda : @primeira
        marcacao.each do |texto|
          passar_para(fase)
          aberta = digitar(abrir, "evaluations_attributes", "Motivo", { "value" => texto }, &da_fase(fase))
          desfeita ? @inscricao.undo_consolidation : passar_para(@segunda)

          %i[html xhr].each do |via|
            recusa(aberta, via: via)

            mostrado = desfeita ? sem_rotulo_no_aviso : digitado_no_aviso.values.flat_map(&:values)
            expect(mostrado).to eq([texto])
            expect(aviso.css("script, img, b")).to be_empty
          end
          recusa(aberta, via: :iframe)
          expect(response.body).not_to include("<script>alert(1)</script>", "<img src=x")
        end
      end
    end

    it "volta igual no campo do formulário aberto" do
      @processo.form_template.fields.first.update!(field_type: field::TEXT)
      marcacao.each do |texto|
        passar_para(@primeira)
        aberta = digitar(parecer_da_primeira(Nota: "9"), nil, "Dado", { "value" => texto })
        passar_para(@segunda)

        recusa(aberta)

        expect(envio_de(pagina_devolvida)["filled_form_attributes"]["fields_attributes"].values.first["value"]).to eq(texto)
      end
    end
  end
end
