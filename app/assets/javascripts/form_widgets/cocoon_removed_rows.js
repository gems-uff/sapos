// A linha que o servidor devolve marcada para remocao (envio recusado) tem de
// voltar escondida. O cocoon faz isso em $(document).on("ready ..."), evento
// que o jQuery 3 nao dispara. Sai quando o cocoon passar a usar
// $(document).ready ou deixar de ser usado.
$(function() {
  $(".remove_fields.existing.destroyed").each(function() {
    $(this).closest("." + ($(this).data("wrapper-class") || "nested-fields")).hide();
  });
});
