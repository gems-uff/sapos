// Edicao total da candidatura (_filled_form_template): o formulario vem do
// servidor num <fieldset disabled>, e a caixa "Habilitar formulario nesta
// submissao" o liga e desliga. Handler delegado, ligado uma vez com a pagina:
// vale para toda edicao inserida depois e nao depende dos scripts de cada uma.
//
// A linha removida (cocoon) aparece ou some com o formulario: so as linhas do
// proprio fieldset (syncRemovedNestedRows, em filled_form_validations.js).
$(document).on("change", ".filled-form-toggle", function() {
  let fieldset = $("#" + $(this).data("filled-class") + "-fieldset");
  fieldset.prop("disabled", !this.checked);
  syncRemovedNestedRows(fieldset);
});
