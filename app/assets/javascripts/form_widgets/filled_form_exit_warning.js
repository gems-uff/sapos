// O aviso de saida da pagina (confirmOnPageExit, em application.js) protege o
// que foi preenchido. No envio de formulario de template que vai descarregar a
// pagina, ele perguntaria se a pessoa quer sair justamente quando ela envia: e
// desligado ai, e so ai. Envio barrado pela validacao (o submit nem dispara),
// cancelado por outro handler, ou que vai por iframe (target) ou por AJAX
// (formulario remoto do jquery_ujs) deixa o aviso armado: a pagina fica, e o
// aviso continua valendo para o resto dela.
//
// Ligado no carregamento do arquivo, delegado no document: o application.js
// carrega o jquery_ujs antes, e o handler de submit dele, que tambem pode
// cancelar o envio, roda antes deste.
$(document).on("submit", "form", function(event) {
  if (event.isDefaultPrevented()) {
    return;
  }
  let form = $(this);
  if (form.find(".filled-form-html-id").length === 0) {
    return;
  }
  if (this.getAttribute("target") !== null || $.rails.isRemote(form)) {
    return;
  }
  window.onbeforeunload = null;
});
