// Validacoes que os campos dos formularios de template registram em
// window.customFormValidations, sob a classe de cada formulario
// (.filled-form-html-id). As telas que enviam esses formularios chamam esta
// funcao no clique do botao de enviar, com o contêiner do proprio formulario:
// false quando o envio nao deve seguir. A validacao do navegador (required,
// padrao, tipo) vem depois, sozinha, no envio.
//
// A mensagem do campo reprovado dentro de area recolhida e responsabilidade do
// handler de "invalid" (reveal_invalid_field.js), tanto para a validacao
// propria quanto para a do navegador.
function runFilledFormValidations(container) {
  disableRemovedNestedRows(container);
  for (let filled_id_def of $(container).find(".filled-form-html-id")) {
    let filled_id = $(filled_id_def).text().trim();
    for (let validation of window.customFormValidations[filled_id] || []) {
      let valid = true;
      try {
        valid = validation();
      } catch (error) {
        console.error(error);
      }
      if (!valid) {
        return false;
      }
    }
  }
  return true;
}

// Linha que o cocoon removeu (formacao, pedido de carta) fica escondida com
// _destroy marcado, e os campos dela continuariam validados: obrigatorio em
// branco, data ou e-mail invalido barrariam o envio sem mensagem, porque o
// campo esta escondido. Desabilitados, eles saem da validacao (do navegador,
// das proprias e do jquery_ujs) e do envio; os escondidos ficam, porque o id e
// o _destroy da linha tem de chegar ao servidor para a remocao acontecer.
//
// E na hora do envio, e nao no evento do cocoon, porque a linha que volta do
// servidor ja marcada (.destroyed, _destroy "true") nao passa por esse evento.
function disableRemovedNestedRows(container) {
  removedNestedRowMarks(container).each(function() {
    $(this).closest(".nested-fields")
      .find("input, select, textarea").not("[type=hidden]")
      .prop("disabled", true);
  });
}

// Na edicao da equipe, a remocao so vai no envio se o _destroy nao esta
// desabilitado, isto e, se a linha nao esta num formulario desligado
// (<fieldset disabled> do "Habilitar"). Linha removida fica escondida se, e
// so se, a remocao dela vai no envio: com o formulario desligado, o registro
// fica no banco, e a linha aparece. Linha sem a marca nao e tocada.
function syncRemovedNestedRows(container) {
  removedNestedRowMarks(container).each(function() {
    $(this).closest(".nested-fields").toggle(this.matches(":disabled"));
  });
}

// O _destroy marcado das linhas removidas pelo cocoon: "1" quando a remocao
// foi na tela, "true" quando a linha volta do servidor ja marcada.
function removedNestedRowMarks(container) {
  return $(container).find("input[type=hidden]").filter(function() {
    return /\[_destroy\]$/.test(this.name) && (this.value === "1" || this.value === "true");
  });
}
