// Validacoes que os campos dos formularios de template registram em
// window.customFormValidations, sob a classe de cada formulario
// (.filled-form-html-id). As telas que enviam esses formularios chamam esta
// funcao no clique do botao de enviar, com o contêiner do proprio formulario:
// false na primeira validacao que reprova.
//
// O campo reprovado dentro de area recolhida (toggable_area, com display:none)
// nao consegue mostrar a mensagem, e o envio pararia sem dizer por que: a area
// abre pelo proprio link "Mostrar" e a mensagem e mostrada de novo.
function runFilledFormValidations(container) {
  for (let filled_id_def of $(container).find(".filled-form-html-id")) {
    let filled_id = $(filled_id_def).text().trim();
    for (let validation of window.customFormValidations[filled_id] || []) {
      try {
        if (!validation()) {
          revealInvalidField(container);
          return false;
        }
      } catch (error) {
        console.error(error);
      }
    }
  }
  return true;
}

function revealInvalidField(container) {
  let field = $(container).find("input:invalid, select:invalid, textarea:invalid")
    .filter(function() { return !$(this).is(":visible"); }).get(0);
  if (!field) {
    return;
  }
  $(field).parents().filter(function() { return this.id && this.style.display === "none"; })
    .each(function() {
      $(`a.visibility-toggle[data-toggable="${this.id}"]`).click();
    });
  if ($(field).is(":visible")) {
    field.reportValidity();
  }
}
