// O jQuery 3 tirou o .size(), e o active_scaffold ainda o chama ao inserir a
// linha do "Adicionar Existente" num subformulario
// (create_associated_record_form). Sai quando o active_scaffold usar .length.
jQuery.fn.size = function() { return this.length; };
