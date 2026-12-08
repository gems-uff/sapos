// O navegador dispara "invalid" no campo que reprova: no envio do formulario,
// em cada campo invalido, na ordem da pagina; no reportValidity() das
// validacoes proprias (filled_form_validations.js), no campo que reporta. Ele
// so mostra a mensagem em campo visivel. Campo dentro de area recolhida
// (toggable_area: titulo com o link a.visibility-toggle e, logo depois dele, o
// corpo com display:none) ficaria sem mensagem, e o envio pararia sem dizer por
// que. Este handler abre as areas em volta do campo dentro do proprio evento,
// e a mensagem sai no mesmo envio.
//
// Por rodada de validacao, atende so o primeiro campo que consegue mostrar: e
// nele que o navegador poe a mensagem, e os seguintes ficam como estao. A
// marca da rodada se limpa num timer, que so roda depois de todos os
// "invalid" da rodada; microtask nao serve, porque o Chrome as roda entre um
// "invalid" e o seguinte.
//
// O evento nao borbulha: o handler escuta na captura, no document, e vale para
// todo formulario da pagina, inclusive os que chegam depois por AJAX.
(function() {
  let handledThisRound = false;

  // O link do titulo logo antes da area, que aponta para ela pelo id. A
  // comparacao e pelo atributo, sem montar seletor: ha id com espaco, e id
  // repetido quando duas edicoes estao abertas na mesma pagina.
  function toggleLinkFor(area) {
    let title = area.previousElementSibling;
    let id = area.getAttribute("id");
    if (!title || id === null) {
      return null;
    }
    for (let link of title.querySelectorAll("a.visibility-toggle")) {
      if (link.getAttribute("data-toggable") === id) {
        return link;
      }
    }
    return null;
  }

  function isVisible(field) {
    return field.getClientRects().length > 0;
  }

  document.addEventListener("invalid", function(event) {
    if (handledThisRound) {
      return;
    }
    let field = event.target;
    let opened = [];
    for (let element = field.parentElement; element; element = element.parentElement) {
      if (element.style.display !== "none") {
        continue;
      }
      let link = toggleLinkFor(element);
      if (!link) {
        continue;
      }
      opened.push({ area: element, link: link, text: link.innerHTML });
      element.style.display = "";
      // O texto que o clique no link poe ao abrir (active_scaffold), para que
      // o "Ocultar" continue fechando a area.
      link.innerHTML = link.getAttribute("data-hide");
    }
    if (!isVisible(field)) {
      // Escondido por outra coisa alem de areas recolhidas: a tela volta como
      // estava, e o proximo campo invalido da rodada tem a vez.
      for (let item of opened) {
        item.area.style.display = "none";
        item.link.innerHTML = item.text;
      }
      return;
    }
    handledThisRound = true;
    setTimeout(function() { handledThisRound = false; }, 0);
  }, true);
})();
