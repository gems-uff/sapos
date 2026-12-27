# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# A lista aninhada do active_scaffold parte de um registro pai de outro
# scaffold (parent_scaffold), por associacao (association) ou por escopo
# nomeado (named_scope). A associacao tem de ser coluna do scaffold do pai; o
# escopo a gem nao confere: vale o nome que vier na URL, declare-o alguem ou
# nao.
#
# Aqui o escopo so vale se o scaffold do pai o declara do jeito da gem, com
# config.nested.add_scoped_link. Nenhum scaffold do SAPOS declara: o parametro
# e ignorado, e a lista abre como a que nao e aninhada, sempre pelo que o
# Ability deixa ler. A lista aninhada por associacao, a que o SAPOS usa, nao
# muda.
#
# Prepend na classe singleton de NestedInfo, em get, e nao no set_nested do
# controller: por get passam os dois pontos da gem que leem o aninhamento da
# requisicao, a lista e o formulario (render_field, em nested[...]), e nos
# dois o nil ja quer dizer "nao aninhado". Como nao e modulo de controller, o
# metodo nao vira acao.
module ActiveScaffoldNestedScope
  def get(model, params)
    return super unless params[:association].nil?
    # Hash ou lista no lugar do nome derrubaria a pagina.
    return unless params[:named_scope].respond_to?(:to_sym)

    nested = super
    nested if nested && declared_scope?(nested)
  end

  private
    def declared_scope?(nested)
      nested.parent_scaffold.active_scaffold_config.action_links.any? do |link|
        declared = link.try(:parameters)&.dig(:named_scope)
        declared.present? && declared.to_s == nested.scope.to_s
      end
    end
end

ActiveScaffold::DataStructures::NestedInfo.singleton_class.prepend(ActiveScaffoldNestedScope)
