# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Leitura da página que volta de uma gravação recusada, para os specs da edição
# interna e da página do candidato.
module RefusedSubmissionHelpers
  # A página que o navegador passa a mostrar: o corpo da resposta, ou o
  # formulário que a resposta em JavaScript põe no lugar do que estava na lista.
  def pagina_devolvida
    corpo = response.body
    if (troca = corpo.match(/ActiveScaffold\.replace\('[^']*', '(.*?)'\);\s*\n\s*ActiveScaffold\.scroll_to/m))
      corpo = JSON.parse(%("#{troca[1].gsub("\\'", "'").gsub("\\`", "`").gsub("\\$", "$").gsub("\t", "\\t").gsub("\n", "\\n")}"))
    end
    Nokogiri::HTML(corpo)
  end

  # O que o navegador mandaria da página: os campos habilitados, com o valor
  # que cada um tem nela.
  def envio_de(pagina)
    campos = pagina.css("input[name^='record['], textarea[name^='record['], select[name^='record[']")
      .reject { |campo| campo.ancestors("fieldset").any? { |grupo| grupo["disabled"] } }
      .reject { |campo| %w[checkbox radio].include?(campo["type"]) && !campo["checked"] }
      .reject { |campo| campo["type"] == "file" }
      .map { |campo| [campo["name"], valor_na_pagina(campo)] }
    Rack::Utils.parse_nested_query(URI.encode_www_form(campos)).fetch("record", {})
  end

  def valor_na_pagina(campo)
    case campo.name
    when "textarea" then campo.text.delete_prefix("\n")
    when "select" then (campo.at_css("option[selected]") || campo.at_css("option")).then { |opcao| opcao ? opcao["value"].to_s : "" }
    else campo["value"].to_s
    end
  end

  # A área do que foi digitado e a página não devolve em campo.
  def aviso
    pagina_devolvida.at_css(".refused-submission")
  end

  # O que a área mostra, por formulário: { "Fase 1 (Parecer)" => { "Nota" => "9" } }.
  def digitado_no_aviso
    aviso.css(".refused-form").to_h do |formulario|
      rotulos = formulario.css("dt").map { |rotulo| rotulo.text.strip }
      [formulario.at_css(".refused-form-name").text.strip, rotulos.zip(formulario.css("dd").map(&:text)).to_h]
    end
  end

  # Os valores que a área mostra sem dizer de que formulário ou campo são.
  def sem_rotulo_no_aviso
    aviso.css(".refused-unnamed li").map(&:text)
  end

  def arquivos_no_aviso
    aviso.css(".refused-files li").map { |item| item.text.strip }
  end

  # O campo que diz, na página devolvida, se o arquivo gravado sai (true) ou fica.
  def marcas_de_remocao
    pagina_devolvida.css("input.remove_file").map { |campo| campo["value"] }
  end

  # As linhas que a edição poderia criar ou alterar, com o histórico delas.
  def linhas_da_selecao
    [
      Admissions::AdmissionApplication, Admissions::LetterRequest, Admissions::AdmissionPhaseEvaluation,
      Admissions::AdmissionPhaseResult, Admissions::FilledForm, Admissions::FilledFormField,
      Admissions::FilledFormFieldScholarity, Admissions::AdmissionPendency, CarrierWave::Storage::ActiveRecord::ActiveRecordFile,
      PaperTrail::Version.where("item_type LIKE 'Admissions::%'"), NotificationLog,
    ].to_h { |modelo| [modelo.table_name, modelo.order(:id).map(&:attributes)] }
  end
end

RSpec.configure do |config|
  config.include RefusedSubmissionHelpers, type: :request
end
