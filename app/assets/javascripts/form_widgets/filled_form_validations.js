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
        // As validacoes rodam na ordem da pagina e limpam a propria mensagem
        // quando passam: o primeiro campo com mensagem e o que reprovou agora.
        // Um campo adiante pode guardar a de um envio anterior.
        revealFirstInvalidField(container, function(field) { return field.validity.customError; });
        return false;
      }
    }
  }
  // As proprias passaram; o navegador ainda confere required, padrao e tipo,
  // e mostra a mensagem do primeiro campo invalido, se ele estiver visivel.
  return !revealFirstInvalidField(container, function() { return true; });
}

// Se o primeiro campo invalido que `accept` aceita esta escondido so por
// areas recolhidas, abre as areas e mostra a mensagem dele: true. Campo
// visivel, ou escondido por outra coisa (linha removida pelo cocoon, widget),
// fica como esta: false.
function revealFirstInvalidField(container, accept) {
  let field = $(container).find("input, select, textarea").filter(function() {
    return !this.disabled && this.willValidate && !this.validity.valid && accept(this);
  }).get(0);
  if (!field || $(field).is(":visible")) {
    return false;
  }
  // A area recolhivel tem, no titulo logo antes dela, o link "Mostrar"
  // (toggable_area).
  let hidden = $(field).parents().filter(function() { return this.style.display === "none"; });
  let links = hidden.map(function() { return $(this).prev().find("a.visibility-toggle").get(0); });
  if (links.length !== hidden.length) {
    return false;
  }
  hidden.show();
  links.each(function() { $(this).html($(this).data("hide")); });
  if (!$(field).is(":visible")) {
    return false;
  }
  field.reportValidity();
  return true;
}
