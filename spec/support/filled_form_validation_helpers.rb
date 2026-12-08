# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Issue #605: o que os specs do envio de formulario de template conferem no
# navegador e que o DOM nao mostra.
#
# O balao da validacao e interface do navegador, fora do DOM. Quando consegue
# mostra-lo, o navegador poe o foco no campo; quando nao consegue (campo
# escondido), o foco fica no botao de enviar. O foco no campo e a prova de que
# a mensagem saiu nele, alem de o campo estar visivel.
#
# O aviso de saida da pagina e o window.onbeforeunload que o application.js
# arma (confirmOnPageExit). Desligado, ele vale null.
module FilledFormValidationHelpers
  # Espera o foco num elemento que casa com o seletor CSS.
  def expect_foco_em(seletor)
    page.document.synchronize do
      focado = page.evaluate_script(<<~JS)
        (function () {
          var el = document.activeElement;
          if (el && el.matches(#{seletor.to_json})) { return ""; }
          return el ? el.outerHTML.slice(0, 200) : "nada";
        })()
      JS
      unless focado.empty?
        raise Capybara::ExpectationNotMet, "o foco não está em #{seletor}, está em: #{focado}"
      end
    end
  end

  # Espera o foco no campo com o rotulo dado (no escopo do `within` corrente).
  def expect_foco_no_campo(rotulo)
    id = find_field(rotulo, visible: :all)[:id]
    expect_foco_em("[id=#{id.to_json}]")
  end

  def aviso_de_saida_armado?
    page.evaluate_script("window.onbeforeunload !== null")
  end

  # Registra, na pagina que vai sair, o estado do aviso no instante em que ela
  # sai (evento beforeunload). O sessionStorage sobrevive a navegacao na mesma
  # aba e origem; aviso_na_saida le o registro na pagina seguinte. Vale tanto
  # para o aviso desligado no clique do botao quanto no evento submit: os dois
  # acontecem antes do beforeunload.
  def registrar_aviso_na_saida
    page.execute_script(<<~JS)
      sessionStorage.removeItem("issue605_aviso_na_saida");
      window.addEventListener("beforeunload", function () {
        sessionStorage.setItem(
          "issue605_aviso_na_saida",
          window.onbeforeunload === null ? "desligado" : "armado"
        );
      });
    JS
  end

  def aviso_na_saida
    page.evaluate_script('sessionStorage.getItem("issue605_aviso_na_saida")')
  end
end
