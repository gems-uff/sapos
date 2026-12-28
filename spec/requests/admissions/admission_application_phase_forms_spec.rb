# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Quais formulários de fase a comissão preenche pela edição da candidatura: os
# da fase em curso. Os das fases já percorridas ficam para leitura, inclusive o
# parecer do próprio avaliador, e só a edição total os altera. A tela e a
# gravação seguem a mesma regra (AdmissionPhase#prepare_application_forms). O
# envio que traz formulário fechado para quem envia é recusado inteiro, com o
# motivo, também na edição total quando a candidatura não está mais na fase do
# formulário; e quem não tem formulário nenhum para preencher não grava nada.
RSpec.describe "Formulários de fase na edição da candidatura", type: :request do
  before(:each) do
    allow(Notifier).to receive(:send_emails)

    inscricao = create_admission_template("Inscricao", { "Dado" => Admissions::FormField::STRING })
    @ficha = create_admission_template("Ficha", { "Resumo" => Admissions::FormField::STRING })
    @parecer = create_admission_template("Parecer", { "Nota" => Admissions::FormField::STRING })
    @complemento = create_admission_template("Complemento", { "Extra" => Admissions::FormField::STRING })
    @processo = create_closed_admission_process(
      inscricao, simple_url: "formularios-de-fase", staff_can_edit: true, require_session: false
    )
    @primeira, @segunda = [1, 2].map do |ordem|
      add_phase(@processo, ordem, shared_form: @ficha, member_form: @parecer, candidate_form: @complemento,
        can_edit_candidate: true)
    end
  end

  # A candidatura passou pela primeira fase, com tudo preenchido, e está na
  # segunda, cujos formulários já existem em branco.
  def candidatura_na_segunda_fase(membro)
    [@primeira, @segunda].each { |fase| add_committee(fase, [membro]) }
    @inscricao = create_application(@processo, name: "Candidata", fields: { "Dado" => "x" }, admission_phase: @primeira)
    preencher(membro, @primeira, "de antes")
    @primeira.create_pendencies_for_candidate(@inscricao)
    @inscricao.update!(admission_phase: @segunda)
    preencher(membro, @segunda, "")
    @segunda.create_pendencies_for_candidate(@inscricao)
  end

  def preencher(membro, fase, valor)
    create_evaluation(@inscricao, fase, membro, fields: { "Nota" => valor })
    create_phase_result(@inscricao, fase, Admissions::AdmissionPhaseResult::SHARED, fields: { "Resumo" => valor })
    create_phase_result(@inscricao, fase, Admissions::AdmissionPhaseResult::CANDIDATE, fields: { "Extra" => valor })
  end

  def usuario(papel)
    return professor_user("fases-membro@ic.uff.br") if papel == :role_professor

    create_confirmed_user([FactoryBot.create(papel)], "fases-membro@ic.uff.br", "Gestor")
  end

  # Os formulários da fase: o parecer, a ficha e o do candidato.
  def formularios(fase)
    inscricao = Admissions::AdmissionApplication.find(@inscricao.id)
    { parecer: inscricao.evaluations.find_by!(admission_phase: fase) }.merge(
      { ficha: Admissions::AdmissionPhaseResult::SHARED, candidato: Admissions::AdmissionPhaseResult::CANDIDATE }
        .transform_values { |modo| inscricao.results.find_by!(admission_phase: fase, mode: modo) }
    )
  end

  def valores(fase)
    formularios(fase).transform_values { |formulario| formulario.filled_form.fields.map(&:value) }
  end

  def todos(valor)
    { parecer: [valor], ficha: [valor], candidato: [valor] }
  end

  # O que a página manda de um formulário de fase já existente.
  def entrada(formulario, valor)
    campo = formulario.filled_form.fields.first
    {
      id: formulario.id, admission_phase_id: formulario.admission_phase_id,
      filled_form_attributes: {
        id: formulario.filled_form.id, enable_submission: "1",
        fields_attributes: { "0" => { id: campo.id, form_field_id: campo.form_field_id, value: valor } },
      },
    }
  end

  def envio(fases, valor, quais: %i[parecer ficha candidato])
    enviados = fases.flat_map { |fase| formularios(fase).slice(*quais).to_a }
    pareceres, resultados = enviados.partition { |nome, _| nome == :parecer }
    { evaluations_attributes: pareceres, results_attributes: resultados }.compact_blank.transform_values do |lista|
      lista.each_with_index.to_h { |(_, formulario), i| [i.to_s, entrada(formulario, valor)] }
    end
  end

  # O navegador grava por três caminhos: xhr, o iframe da lista e a página
  # inteira.
  def gravar(record, caminho: :html, edicao_total: false)
    total = edicao_total ? "1" : ""
    params = { can_edit_override: total, override: total, record: record }
    params[:iframe] = "true" if caminho == :iframe
    patch admission_application_path(@inscricao), xhr: caminho == :xhr, params: params
  end

  # O que o navegador manda da edição aberta agora, sem mudar nada: os campos
  # habilitados da página, como vieram. Na edição total cada formulário só vai
  # inteiro com a caixa "Habilitar" dele marcada (`habilitar`).
  def envio_da_pagina(habilitar: false, **params)
    get edit_admission_application_path(@inscricao), params: params
    expect(response).to have_http_status(:ok)
    campos = Nokogiri::HTML(response.body)
      .css("input[name^='record['], textarea[name^='record['], select[name^='record[']")
      .reject { |campo| campo["type"] == "checkbox" && !campo["checked"] && !(habilitar && campo["class"] == "filled-form-toggle") }
      .reject { |campo| !habilitar && campo.ancestors("fieldset").any? { |grupo| grupo["disabled"] } }
      .map { |campo| [campo["name"], campo["value"].to_s] }
    Rack::Utils.parse_nested_query(URI.encode_www_form(campos)).fetch("record", {})
  end

  # O mesmo envio, com `valor` digitado nos formulários de fase.
  def digitar(record, valor)
    record.slice("evaluations_attributes", "results_attributes").each_value do |entradas|
      entradas.each_value do |entrada|
        entrada["filled_form_attributes"]["fields_attributes"].each_value { |campo| campo["value"] = valor }
      end
    end
    record
  end

  def fechado
    I18n.t("activerecord.errors.models.admissions/admission_application.update_closed_form")
  end

  # Nada gravado, nem o que a fase em curso aceitaria, e o motivo na tela, que
  # volta pronta para outro envio.
  def espera_envio_recusado
    antes = estado
    yield
    expect(estado).to eq(antes)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(fechado)
    expect(response.body).to match(/type=\\*["']submit/)
  end

  def estado
    [
      Admissions::AdmissionApplication.find(@inscricao.id).attributes,
      Admissions::AdmissionPhaseEvaluation.count, Admissions::AdmissionPhaseResult.count,
      Admissions::FilledForm.order(:id).pluck(:id, :is_filled, :updated_at),
      Admissions::FilledFormField.order(:id).pluck(:id, :value, :updated_at),
      @inscricao.pendencies.order(:id).pluck(:id, :status),
    ]
  end

  # Os formulários de fase que a tela aberta oferece para preencher, em pares
  # [fase, formulário].
  def oferecidos(**params)
    get edit_admission_application_path(@inscricao), params: params
    expect(response).to have_http_status(:ok)
    pagina = Nokogiri::HTML(response.body)
    pagina.css("input[name$='[admission_phase_id]']").map do |campo|
      modo = pagina.at_css("input[name='#{campo["name"].sub("admission_phase_id", "mode")}']")
      nome = { nil => :parecer, Admissions::AdmissionPhaseResult::SHARED => :ficha,
               Admissions::AdmissionPhaseResult::CANDIDATE => :candidato }.fetch(modo && modo["value"])
      [Admissions::AdmissionPhase.find(campo["value"]), nome]
    end
  end

  def da_fase(*fases, quais: %i[parecer ficha candidato])
    fases.product(quais)
  end

  %i[role_professor role_administrador role_coordenacao role_secretaria].each do |papel|
    describe "#{papel}, das comissões das duas fases" do
      before(:each) do
        @membro = usuario(papel)
        candidatura_na_segunda_fase(@membro)
        sign_in @membro
      end

      it "só tem para preencher os formulários da fase em curso, e lê os da anterior" do
        expect(oferecidos).to match_array(da_fase(@segunda))
        expect(response.body).to include("de antes")
      end

      it "não altera o próprio parecer da fase anterior" do
        gravar(envio([@primeira], "outro", quais: [:parecer]))

        expect(valores(@primeira)).to eq(todos("de antes"))
      end

      it "não altera o formulário do candidato da fase anterior, mesmo que a atual deixe editá-lo" do
        gravar(envio([@primeira], "outro", quais: [:candidato]))

        expect(valores(@primeira)).to eq(todos("de antes"))
      end

      it "controle: grava os formulários da fase em curso" do
        gravar(envio([@segunda], "novo"))

        expect(valores(@segunda)).to eq(todos("novo"))
      end

      it "não grava a edição aberta na fase anterior, e grava a página recarregada" do
        @inscricao.update!(admission_phase: @primeira)
        aberta = digitar(envio_da_pagina, "digitado")
        @inscricao.update!(admission_phase: @segunda)

        espera_envio_recusado { gravar(aberta) }

        gravar(digitar(envio_da_pagina, "digitado"))
        expect(valores(@primeira)).to eq(todos("de antes"))
        expect(valores(@segunda)).to eq(todos("digitado"))
      end
    end
  end

  describe "o membro das comissões das duas fases" do
    before(:each) do
      @membro = usuario(:role_professor)
      candidatura_na_segunda_fase(@membro)
      sign_in @membro
    end

    %i[xhr iframe html].each do |caminho|
      it "gravando por #{caminho} formulários das duas fases, não altera nenhum e lê o motivo" do
        espera_envio_recusado { gravar(envio([@primeira, @segunda], "novo"), caminho: caminho) }
      end

      it "controle: gravando por #{caminho} o que a página manda, altera os da fase em curso" do
        gravar(digitar(envio_da_pagina, "novo"), caminho: caminho)

        expect(response.body).not_to include(fechado)
        expect(valores(@primeira)).to eq(todos("de antes"))
        expect(valores(@segunda)).to eq(todos("novo"))
      end
    end

    { parecer: "o parecer", ficha: "a ficha", candidato: "o formulário do candidato" }.each do |nome, descricao|
      it "não grava o parecer da fase em curso quando o envio traz também #{descricao} da anterior" do
        da_anterior = envio([@primeira], "outro", quais: [nome]).transform_values { |entradas| { "9" => entradas["0"] } }

        espera_envio_recusado { gravar(envio([@segunda], "novo", quais: [:parecer]).deep_merge(da_anterior)) }
      end
    end

    it "não grava a edição aberta numa fase depois que a candidatura volta à anterior" do
      aberta = digitar(envio_da_pagina, "digitado")
      @inscricao.undo_consolidation

      espera_envio_recusado { gravar(aberta) }
    end

    it "não grava o formulário de inscrição aberto na fase que deixava editá-lo" do
      @segunda.update!(can_edit_candidate: false)
      @inscricao.update!(admission_phase: @primeira)
      inscricao = envio_da_pagina.slice("name", "filled_form_attributes")
      expect(inscricao.keys).to eq(%w[name filled_form_attributes])
      @inscricao.update!(admission_phase: @segunda)

      inscricao.each do |chave, valor|
        espera_envio_recusado { gravar(envio([@segunda], "novo", quais: [:parecer]).merge(chave => valor)) }
      end
    end

    it "não grava nada quando o envio traz o formulário do candidato, na fase que não deixa editá-lo" do
      @segunda.update!(can_edit_candidate: false)

      espera_envio_recusado { gravar(envio([@segunda], "novo")) }
    end

    it "controle: na fase que não deixa editar o candidato, preenche o parecer e a ficha" do
      @segunda.update!(can_edit_candidate: false)

      expect(oferecidos).to include(*da_fase(@segunda, quais: %i[parecer ficha]))
      expect(oferecidos).not_to include([@segunda, :candidato])
      gravar(digitar(envio_da_pagina, "novo"))
      expect(valores(@segunda)).to eq(todos("novo").merge(candidato: [""]))
    end

    it "controle: preenche os da fase cuja consolidação deu erro" do
      @inscricao.update!(status: Admissions::AdmissionApplication::ERROR)

      expect(oferecidos).to include(*da_fase(@segunda))
      gravar(envio([@segunda], "novo"))
      expect(valores(@segunda)).to eq(todos("novo"))
    end

    it "controle: volta a preencher os da primeira fase quando a candidatura volta a ela" do
      @inscricao.undo_consolidation

      expect(@inscricao.reload.admission_phase).to eq(@primeira)
      expect(oferecidos).to match_array(da_fase(@primeira))
      gravar(envio([@primeira], "revisto"))
      expect(valores(@primeira)).to eq(todos("revisto"))
    end
  end

  describe "quem não é da comissão da fase em curso" do
    before(:each) { candidatura_na_segunda_fase(usuario(:role_professor)) }

    it "controle: continua recusado, com o motivo" do
      outro = professor_user("fases-outro@ic.uff.br")
      Admissions::AdmissionPendency.create!(
        admission_application: @inscricao, admission_phase: @primeira, user: outro,
        mode: Admissions::AdmissionPendency::MEMBER, status: Admissions::AdmissionPendency::OK
      )
      sign_in outro

      gravar(envio([@primeira, @segunda], "novo"))

      expect(response.body).to include(
        I18n.t("activerecord.errors.models.admissions/admission_application.update_not_allowed")
      )
      expect(valores(@primeira)).to eq(todos("de antes"))
      expect(valores(@segunda)).to eq(todos(""))
    end
  end

  %i[role_administrador role_coordenacao role_secretaria].each do |papel|
    describe "#{papel}, pela edição total" do
      before(:each) do
        candidatura_na_segunda_fase(usuario(:role_professor))
        sign_in create_confirmed_user([FactoryBot.create(papel)], "fases-gestor@ic.uff.br", "Gestor")
      end

      it "controle: altera os formulários de todas as fases percorridas" do
        expect(oferecidos(override: true)).to match_array(da_fase(@primeira, @segunda))

        gravar(envio([@primeira, @segunda], "corrigido"), edicao_total: true)

        expect(valores(@primeira)).to eq(todos("corrigido"))
        expect(valores(@segunda)).to eq(todos("corrigido"))
      end

      it "controle: grava o que a página manda, também a que foi aberta na fase anterior" do
        gravar(envio_da_pagina(override: true).merge("name" => "Nome corrigido"), edicao_total: true)

        expect(@inscricao.reload.name).to eq("Nome corrigido")
        expect(valores(@primeira)).to eq(todos("de antes"))

        @inscricao.update!(admission_phase: @primeira)
        aberta = envio([@primeira], "corrigido")
        @inscricao.update!(admission_phase: @segunda)
        gravar(aberta, edicao_total: true)

        expect(valores(@primeira)).to eq(todos("corrigido"))
      end

      it "controle: grava o que a página manda com todos os formulários habilitados e preenchidos" do
        enviado = digitar(envio_da_pagina(habilitar: true, override: true), "corrigido")
        expect(enviado["results_attributes"].size + enviado["evaluations_attributes"].size).to eq(6)

        gravar(enviado, edicao_total: true)

        expect(response).to have_http_status(:redirect)
        expect(valores(@primeira)).to eq(todos("corrigido"))
        expect(valores(@segunda)).to eq(todos("corrigido"))
      end

      it "não grava a edição aberta numa fase depois que a candidatura volta à anterior, e grava a recarregada" do
        aberta = digitar(envio_da_pagina(habilitar: true, override: true), "digitado")
        @inscricao.undo_consolidation

        espera_envio_recusado { gravar(aberta.merge("name" => "Outro nome"), edicao_total: true) }

        gravar(digitar(envio_da_pagina(habilitar: true, override: true), "digitado"), edicao_total: true)
        expect(valores(@primeira)).to eq(todos("digitado"))
        expect(valores(@segunda)).to eq(todos(""))
      end

      it "controle: altera os da candidatura já decidida" do
        @inscricao.update!(status: Admissions::AdmissionApplication::APPROVED)

        gravar(envio([@primeira, @segunda], "corrigido"), edicao_total: true)

        expect(valores(@primeira)).to eq(todos("corrigido"))
        expect(valores(@segunda)).to eq(todos("corrigido"))
      end
    end
  end

  describe "a edição total aberta antes de a candidatura voltar de fase" do
    before(:each) do
      candidatura_na_segunda_fase(usuario(:role_professor))
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "fases-gestor@ic.uff.br", "Gestor")
    end

    def total_habilitada
      digitar(envio_da_pagina(habilitar: true, override: true), "digitado")
    end

    %i[xhr iframe html].each do |caminho|
      it "gravando por #{caminho}, é recusada com o motivo" do
        aberta = total_habilitada
        @inscricao.undo_consolidation

        espera_envio_recusado { gravar(aberta, caminho: caminho, edicao_total: true) }
      end
    end

    { parecer: "o parecer", ficha: "a ficha", candidato: "o formulário do candidato" }.each do |nome, descricao|
      it "não grava o nome quando o envio traz também #{descricao} da fase desfeita" do
        da_desfeita = envio([@segunda], "digitado", quais: [nome])
        @inscricao.undo_consolidation

        espera_envio_recusado { gravar(da_desfeita.merge(name: "Outro nome"), edicao_total: true) }
      end
    end

    it "não grava quando a candidatura volta para antes das fases" do
      aberta = total_habilitada
      2.times { @inscricao.undo_consolidation }
      expect(@inscricao.reload.admission_phase).to be_nil

      espera_envio_recusado { gravar(aberta, edicao_total: true) }
    end

    it "não grava o resultado da consolidação que foi desfeita" do
      @primeira.update!(consolidation_form: create_consolidation_template("Consolidacao", { "Media" => code_field("{{ 5 }}") }))
      create_phase_result(@inscricao, @primeira, Admissions::AdmissionPhaseResult::CONSOLIDATION, fields: { "Media" => "5" })
      aberta = total_habilitada
      @inscricao.undo_consolidation

      espera_envio_recusado do
        gravar(aberta.merge("results_attributes" => aberta["results_attributes"].select { |_, entrada|
          entrada["mode"] == Admissions::AdmissionPhaseResult::CONSOLIDATION
        }), edicao_total: true)
      end
    end

    # A caixa "Habilitar" desligada diz que o formulário não faz parte do
    # envio: dele só vão os campos escondidos, e nada do que foi digitado se
    # perde.
    it "controle: grava o que foi habilitado, se o da fase desfeita não foi" do
      aberta = envio_da_pagina(override: true).merge(envio([@primeira], "corrigido", quais: [:parecer]))
      @inscricao.undo_consolidation

      gravar(aberta.merge("name" => "Nome corrigido"), edicao_total: true)

      expect(@inscricao.reload.name).to eq("Nome corrigido")
      expect(valores(@primeira)[:parecer]).to eq(["corrigido"])
    end

    [
      ["com a consolidação em Erro", ->(i) { i.update!(status: Admissions::AdmissionApplication::ERROR) }],
      ["já decidida", ->(i) { i.update!(status: Admissions::AdmissionApplication::REPROVED) }],
      ["antes das fases", ->(i) { i.update!(admission_phase: nil) }],
      ["que voltou à primeira fase", ->(i) { i.undo_consolidation }],
    ].each do |situacao, mudar|
      it "controle: grava todos os formulários que a página da candidatura #{situacao} oferece" do
        mudar.call(@inscricao)
        aberta = total_habilitada
        fases = oferecidos(override: true).map(&:first).uniq

        gravar(aberta.merge("name" => "Nome corrigido"), edicao_total: true)

        expect(response).to have_http_status(:redirect)
        expect(@inscricao.reload.name).to eq("Nome corrigido")
        [@primeira, @segunda].each do |fase|
          expect(valores(fase)).to eq(todos(fases.include?(fase) ? "digitado" : { @primeira => "de antes", @segunda => "" }[fase]))
        end
      end
    end
  end

  it "controle: o candidato preenche pela página pública o formulário dele na fase em curso" do
    candidatura_na_segunda_fase(usuario(:role_professor))

    put admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token),
      params: { record: envio([@segunda], "do candidato", quais: [:candidato]) }

    expect(response).to have_http_status(:redirect)
    expect(valores(@segunda)).to eq(todos("").merge(candidato: ["do candidato"]))
  end

  # A candidatura está numa fase sem nada que o membro possa preencher. Da
  # primeira fase ficou a pendência de outro avaliador, que não deu parecer, e
  # nenhum formulário dela foi criado.
  describe "sem formulário para preencher" do
    def candidatura_sem_formulario(membro, **fase)
      @segunda.update!({ shared_form: nil, member_form: nil, candidate_form: nil, can_edit_candidate: false }.merge(fase))
      add_committee(@primeira, [membro, professor_user("fases-ausente@ic.uff.br")])
      add_committee(@segunda, [membro])
      @inscricao = create_application(@processo, name: "Candidata", fields: { "Dado" => "x" }, admission_phase: @primeira)
      @primeira.create_pendencies_for_candidate(@inscricao)
      @inscricao.update!(admission_phase: @segunda)
      @segunda.create_pendencies_for_candidate(@inscricao)
    end

    def novo_parecer(membro, fase)
      { evaluations_attributes: { "0" => {
        user_id: membro.id, admission_phase_id: fase.id,
        filled_form_attributes: {
          enable_submission: "1",
          fields_attributes: { "0" => { form_field_id: @parecer.fields.first.id, value: "novo" } },
        },
      } } }
    end

    def linhas
      [
        Admissions::AdmissionPhaseEvaluation, Admissions::AdmissionPhaseResult,
        Admissions::FilledForm, Admissions::FilledFormField,
      ].to_h { |modelo| [modelo.table_name, modelo.count] }
    end

    # A edição volta para leitura, com o motivo e sem o botão de gravar.
    def espera_recusa
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(
        I18n.t("activerecord.errors.models.admissions/admission_application.update_not_allowed")
      )
      expect(response.body).to include("Dado")
      expect(response.body).not_to match(/type=\\*["']submit/)
    end

    %i[role_professor role_administrador role_coordenacao role_secretaria].each do |papel|
      describe "#{papel}, na comissão da fase" do
        before(:each) do
          @membro = usuario(papel)
          sign_in @membro
        end

        { "sem formulário nenhum" => {}, "só com o formulário do candidato" => :candidate_form }.each do |descricao, form|
          it "não cria formulário na fase #{descricao}, e diz por que não gravou" do
            candidatura_sem_formulario(@membro, **(form.present? ? { form => @complemento } : {}))
            expect(oferecidos).to eq([])

            expect { gravar({ name: "Outro nome" }) }.not_to change { linhas }

            espera_recusa
            expect(@inscricao.reload.name).to eq("Candidata")
          end
        end

        it "controle: grava na fase com parecer, e o formulário nasce preenchido" do
          candidatura_sem_formulario(@membro, member_form: @parecer)

          gravar(novo_parecer(@membro, @segunda))

          parecer = @inscricao.evaluations.find_by!(admission_phase: @segunda, user: @membro)
          expect(parecer.filled_form.is_filled).to be(true)
          expect(parecer.filled_form.fields.map(&:value)).to eq(["novo"])
        end
      end
    end

    describe "o membro das comissões das duas fases" do
      before(:each) do
        @membro = usuario(:role_professor)
        sign_in @membro
      end

      %i[xhr iframe html].each do |caminho|
        it "gravando por #{caminho} o parecer que ficou por dar, é recusado com o motivo" do
          candidatura_sem_formulario(@membro)

          expect { gravar(novo_parecer(@membro, @primeira), caminho: caminho) }.not_to change { linhas }

          espera_recusa
        end
      end

      it "controle: grava na fase que só deixa editar o candidato" do
        candidatura_sem_formulario(@membro, can_edit_candidate: true)
        campo = @inscricao.filled_form.fields.first

        gravar({ filled_form_attributes: {
          id: @inscricao.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => { id: campo.id, form_field_id: campo.form_field_id, value: "corrigido" } },
        } })

        expect(campo.reload.value).to eq("corrigido")
      end
    end

    it "controle: a edição total grava na mesma fase" do
      candidatura_sem_formulario(usuario(:role_professor))
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "fases-gestor@ic.uff.br", "Gestor")

      gravar({ name: "Nome corrigido" }, edicao_total: true)

      expect(@inscricao.reload.name).to eq("Nome corrigido")
    end
  end
end
