# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Na edicao administrativa da candidatura (override), o formulario do candidato
# nasce desabilitado: o administrador esta ali para lancar resultado de fase, nao
# para preencher a inscricao no lugar de quem se inscreveu. Quem desabilita e o
# bloco guardado por can_disable_submission em _filled_form_template.
#
# Tres coisas dependem de *como* ele desabilita, e nenhuma delas aparece em
# request spec -- so o navegador as expoe. Um campo desabilitado por um
# <fieldset disabled> ancestral nao tem o atributo `disabled`, e a propriedade
# `disabled` dele continua false; so o seletor :disabled enxerga o fieldset.
#
# 1. As validacoes de cliente registradas em window.customFormValidations tem de
#    se calar com o formulario desabilitado. Se alguma nao se cala, o campo
#    obrigatorio vazio veta o submit em _custom_forms_form_column, e o botao
#    "Atualizar" para de funcionar sem dizer nada -- o sintoma da #677.
#
# 2. O jquery_ujs tambem veta o submit quando acha campo obrigatorio vazio, e o
#    seletor dele (requiredInputSelector) exclui so quem tem o atributo
#    `disabled`. O RADIO nao emite `required` e nao passa por ali; o STRING
#    emite, e e por isso que os dois tem exemplo proprio.
#
# 3. O asterisco vermelho de campo obrigatorio vem de custom/admissions.scss por
#    seletor ancorado em .filled-form-html-id. Envolver os campos em outro
#    elemento pode tira-los do alcance do seletor e apagar o asterisco nesta
#    tela -- que nao e coberta por admission_apply_required_marker_spec,
#    restrito a tela publica.
RSpec.describe "Candidatura: edicao administrativa com formulario desabilitado",
               type: :feature, js: true do
  include AdmissionsScenarioHelpers

  before(:each) do
    @role_adm = FactoryBot.create(:role_administrador)
    @user = create_confirmed_user([@role_adm])
    login_as(@user)
  end

  def setup_application(field_name, field_definition)
    setup_application_with(field_name => field_definition)
  end

  def setup_application_with(fields)
    @template = create_admission_template("Inscricao", fields)
    @process = create_closed_admission_process(
      @template, simple_url: "desabilitado-#{SecureRandom.hex(4)}"
    )
    @phase = add_phase(@process, 1)
    @application = create_application(
      @process, name: "Ana", admission_phase: @phase
    )
  end

  def edit_div_selector
    "#as_admissions__admission_applications-#{@application.id}-edit-div"
  end

  def open_override_edit
    visit_candidate_list
    open_override_edit_on_list
  end

  def visit_candidate_list
    visit admission_applications_path(
      admission_process_id: @process.id, admission_phase_id: @phase.id,
      simple_view: "1"
    )
  end

  def open_override_edit_on_list
    within(find("tr", text: @application.name)) do
      find(".advanced-config").click
      find(".edit-override").click
    end
    expect(page).to have_selector(edit_div_selector)
  end

  def field_input(field_name, selector)
    find("#{edit_div_selector} li.form-element", text: field_name)
      .find(selector, visible: :all, match: :first)
  end

  def submit_override_edit
    form = find(edit_div_selector).find(:xpath, "./ancestor::form")
    within(form) do
      find("input[type='submit'][value='Atualizar']", visible: :all).click
    end
    wait_for_ajax
  end

  it "nao bloqueia o Atualizar por causa de RADIO obrigatorio do formulario desabilitado" do
    setup_application("Bolsa", {
      field_type: Admissions::FormField::RADIO,
      configuration: { "required" => true, "values" => ["Sim", "Nao"] }
    })
    open_override_edit

    # Precondicao: o formulario do candidato esta desabilitado nesta submissao --
    # medida pelo estado efetivo, que e o que o usuario ve.
    expect(field_input("Bolsa", "input[type=radio]")).to be_disabled

    submit_override_edit

    # O submit tem de sair: a linha sai do modo de edicao. Se o veto disparar,
    # a linha fica aberta para sempre, sem mensagem nenhuma.
    expect(page).to have_no_selector(edit_div_selector)
  end

  it "nao bloqueia o Atualizar por causa de STRING obrigatorio do formulario desabilitado" do
    setup_application("Nome social", {
      field_type: Admissions::FormField::STRING,
      configuration: { "required" => true }
    })
    open_override_edit

    # Precondicao: o campo emite `required` -- e o que o poe no alcance do
    # jquery_ujs -- e esta desabilitado pelo estado efetivo.
    expect(field_input("Nome social", "input[required]")).to be_disabled

    submit_override_edit

    expect(page).to have_no_selector(edit_div_selector)
  end

  # Uma lista de caixas cujas opcoes vem de SQL pode chegar sem opcao nenhuma,
  # e o check_count dela nao pode estourar: no jQuery 1.x, uma excecao num
  # ready trava a fila, e os scripts dos campos seguintes nao rodam. O toggle
  # do formulario nao depende dessa fila (handler delegado).
  def string_e_caixas(sql_das_opcoes:)
    fields = {
      "Nome social" => Admissions::FormField::STRING
    }
    unless sql_das_opcoes.nil?
      fields["Areas"] = {
        field_type: Admissions::FormField::COLLECTION_CHECKBOX,
        configuration: {
          "values_use_sql" => "1", "values_sql" => sql_das_opcoes,
          "maxselection" => 1
        }
      }
    end
    # Campo depois da lista, com script que registra validacao no ready.
    fields["Bolsa"] = {
      field_type: Admissions::FormField::RADIO,
      configuration: { "required" => true, "values" => ["Sim", "Nao"] }
    }
    setup_application_with(fields)
  end

  def script_do_campo_seguinte_rodou?
    page.evaluate_script("Object.values(window.customFormValidations).flat().length") == 1
  end

  def habilitar_e_conferir_campo_liberado
    open_override_edit
    within(edit_div_selector) do
      check "Habilitar formulário nesta submissão"
    end
    expect(field_input("Nome social", "input[type=text]")).not_to be_disabled
  end

  it "controle: o toggle libera o formulario sem a lista de caixas" do
    string_e_caixas(sql_das_opcoes: nil)
    habilitar_e_conferir_campo_liberado
  end

  it "controle: o toggle libera o formulario com a lista de caixas com opcoes" do
    string_e_caixas(sql_das_opcoes: "SELECT 'Uma' UNION SELECT 'Outra'")
    habilitar_e_conferir_campo_liberado
  end

  it "controle: o script do campo depois da lista com opcoes roda" do
    string_e_caixas(sql_das_opcoes: "SELECT 'Uma' UNION SELECT 'Outra'")
    open_override_edit
    expect(script_do_campo_seguinte_rodou?).to be true
  end

  it "o toggle libera o formulario com a lista de caixas sem opcao nenhuma" do
    string_e_caixas(sql_das_opcoes: "SELECT 'Nenhuma' WHERE 1 = 0")
    habilitar_e_conferir_campo_liberado
  end

  it "o script do campo depois da lista sem opcao nenhuma roda" do
    string_e_caixas(sql_das_opcoes: "SELECT 'Nenhuma' WHERE 1 = 0")
    open_override_edit
    expect(script_do_campo_seguinte_rodou?).to be true
  end

  # O formulario vem desabilitado do servidor e so o toggle o libera. Um script
  # de outra parte da pagina que falhe nao pode tirar o toggle de servico.
  it "o toggle libera o formulario mesmo com um script anterior da pagina quebrado" do
    string_e_caixas(sql_das_opcoes: nil)
    visit_candidate_list
    page.execute_script("try { $(function () { throw new Error('script quebrado'); }); } catch (e) {}")
    open_override_edit_on_list
    within(edit_div_selector) do
      check "Habilitar formulário nesta submissão"
    end
    expect(field_input("Nome social", "input[type=text]")).not_to be_disabled
  end

  context "com escolaridade" do
    before(:each) do
      setup_application("Formacao", {
        field_type: Admissions::FormField::SCHOLARITY,
        configuration: { "values" => ["Graduação"], "statuses" => ["Completo"] }
      })
      open_override_edit
    end

    def itens = all("#{edit_div_selector} .scholarity", visible: true)

    it "controle: com o formulario desligado, adicionar formacao nao acrescenta item" do
      antes = itens.size
      within(edit_div_selector) { click_link "Adicionar formação" }
      expect(itens.size).to eq(antes)
    end

    it "controle: com o formulario ligado, adicionar formacao acrescenta item" do
      antes = itens.size
      within(edit_div_selector) do
        check "Habilitar formulário nesta submissão"
        click_link "Adicionar formação"
      end
      expect(page).to have_css("#{edit_div_selector} .scholarity", visible: true, count: antes + 1)
    end
  end

  it "mantem o asterisco vermelho no rotulo do campo obrigatorio" do
    setup_application("Bolsa", {
      field_type: Admissions::FormField::RADIO,
      configuration: { "required" => true, "values" => ["Sim", "Nao"] }
    })
    open_override_edit

    marker = page.evaluate_script(<<~JS)
      (function () {
        var scope = document.querySelector(#{edit_div_selector.to_json});
        var label = Array.from(scope.querySelectorAll("li.form-element dt label"))
          .find(function (l) { return l.textContent.trim() === "Bolsa"; });
        if (!label) { return null; }
        var s = getComputedStyle(label, "::after");
        return { content: s.content, color: s.color };
      })()
    JS

    expect(marker).not_to be_nil
    expect(marker["content"]).to eq('"*"')
    expect(marker["color"]).to eq("rgb(255, 0, 0)")
  end
end
