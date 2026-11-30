// Validacoes que os campos dos formularios de template registram em
// window.customFormValidations, sob a classe de cada formulario
// (.filled-form-html-id). As telas que enviam esses formularios chamam esta
// funcao no clique do botao de enviar, com o contêiner do proprio formulario:
// false quando o envio nao deve seguir.
//
// Campo reprovado dentro de area recolhida (toggable_area, com display:none)
// nao consegue mostrar a mensagem, e o envio pararia sem dizer por que. Isso
// vale para a validacao propria do campo e para a do navegador (required de
// campo comum): a area do campo reprovado abre e a mensagem aparece.
function runFilledFormValidations(container) {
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
        // A validacao propria deixa a mensagem no campo (setCustomValidity).
        revealHiddenInvalidField(container, function(field) { return field.validity.customError; });
        return false;
      }
    }
  }
  // As proprias passaram; o navegador ainda confere required, padrao e tipo,
  // mas nao mostra a mensagem de campo escondido.
  return !revealHiddenInvalidField(container, function() { return true; });
}

// Abre as areas recolhidas em volta do primeiro campo invalido escondido que
// `accept` aceita e mostra a mensagem dele. true se achou um.
function revealHiddenInvalidField(container, accept) {
  let field = $(container).find("input, select, textarea").filter(function() {
    return !this.disabled && this.willValidate && !this.validity.valid &&
      !$(this).is(":visible") && accept(this);
  }).get(0);
  if (!field) {
    return false;
  }
  $(field).parents().filter(function() { return this.style.display === "none"; }).each(function() {
    // O link "Mostrar" da area fica no titulo logo antes dela (toggable_area).
    let link = $(this).prev().find("a.visibility-toggle");
    $(this).show();
    link.html(link.data("hide"));
  });
  if ($(field).is(":visible")) {
    field.reportValidity();
  }
  return true;
}
