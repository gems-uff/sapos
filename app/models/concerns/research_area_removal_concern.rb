# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Para o modelo cujo formulário tira ligações com área de pesquisa
# (ResearchAreaLinkConcern). O writer da associação apaga a ligação assim que
# recebe o envio, antes de as linhas que saem junto serem apagadas; recusar ali
# impediria tirar a área e a linha de uma vez. A conferência fica então para a
# validação, com o envio inteiro aplicado, e a recusa desfaz a transação.
#
# A associação usa before_remove: :check_research_lines_on_validation. Quem
# tirar a ligação por ela fora do formulário tem de validar o registro depois.
module ResearchAreaRemovalConcern
  extend ActiveSupport::Concern

  included do
    validate :removed_research_areas_not_in_use
  end

  private
    def check_research_lines_on_validation(link)
      link.research_lines_checked_by_form = true
      (@removed_research_area_links ||= []) << link
    end

    def removed_research_areas_not_in_use
      @removed_research_area_links&.each { |link| link.keep_area_of_research_lines(errors) }
    end
end
