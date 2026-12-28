# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# O campo que se atualiza dentro de um subformulario (update_columns) pede ao
# servidor o campo novo por POST render_field, no scaffold da linha, e diz em
# scope onde a linha esta no formulario pai:
# [scholarship_durations][12] e a alocacao 12 da matricula. A gem nao confere
# se o scope segue o formato que as telas montam.
#
# Aqui o scope so anda como as telas o montam: cada parte e associacao da
# classe do registro em que esta (a classe do proprio registro, entao vale
# tambem depois de associacao polimorfica); o registro que tem id tem de ser um
# que o Ability deixa ler; e o do fim tem de ser do modelo do scaffold que
# responde, porque a coluna e dele.
#
# A leitura e conferida no registro guardado no banco. A linha gravada que o
# formulario manda de volta chega aqui como copia em memoria, com os dados do
# banco e os do formulario por cima, e responde new_record?. Linha nova nao tem
# id, e id que nao existe no banco nao tem o que ler: as duas passam.
#
# O scope fora do formato da nil, a resposta da gem para a parte que nao
# existe: o campo sai de um registro novo do proprio scaffold. Nao pode ser
# recusa: o formulario que cria aluno e matricula a partir da candidatura manda
# um scope que nao segue o formato (_enrollment), e depende desse nil. O
# registro que o usuario nao le nao chega ao campo.
#
# O find_from_scope substitui o da gem, sem super: quem a atualizar compara os
# dois.
#
# O pedido que nao aponta para campo nenhum do formulario volta sem campo, a
# resposta que a gem da a coluna que o scaffold nao conhece: a coluna que o
# registro novo nao sabe receber, o scope sem parte nenhuma, e o envio que nao
# traz a linha do scope quando ela tambem nao esta no banco. A gem levantaria
# excecao, que vira e-mail de erro. A linha so faz falta depois que o
# find_from_scope nao a achou, por isso essa conferencia e no
# updated_record_with_form. Sem formulario nenhum (record) nao ha linha a achar;
# a excecao e o pedido da candidatura, acima, que segue pela gem.
#
# Prepend no modulo, porque ele e incluido em cada controller pela chamada
# active_scaffold e ficaria na frente de um metodo do ApplicationController.
# protected como na gem: publico, viraria acao em todo controller.
module ActiveScaffoldRenderFieldScope
  protected
    def render_field_for_update_columns
      return unless render_field_in_form?

      catch(:render_field_not_in_form) { return super }
      @columns = nil
    end

    def updated_record_with_form(columns, attributes, scope)
      if attributes && scope && !attributes.dig(*scope_parts(scope)).respond_to?(:key?)
        throw :render_field_not_in_form
      end
      super
    end

    def find_from_scope(parent, scope)
      parts = scope[1..-2].split("][")
      record = parent

      while parts.present?
        association = record.class.reflect_on_association(parts.shift)
        return if association.nil?

        record = record_in_scope(record, association, parts)
        return unless record && readable_in_scope?(record)
      end

      record if record.is_a?(self.class.active_scaffold_config.model)
    end

  private
    # O pedido sem coluna nenhuma nao e deste initializer: segue pela gem.
    def render_field_in_form?
      return true if params[:column].nil?

      column = active_scaffold_config.columns[params[:column].to_s]
      return false if column.nil?
      return false unless params[:scope].nil? || scope_in_form?(params[:scope])
      return active_scaffold_config.model.new.respond_to?(:"#{column.name}=") unless column.send_form_on_update_column

      params[:scope].nil? || params[:parent_controller].nil? || params[:record].present? || form_not_needed?
    end

    # O formulario de aluno e matricula da candidatura nao manda o record. A gem
    # responde porque o scope dele nao segue o formato e porque ela so le o
    # formulario do pai que o usuario pode criar, e candidatura ninguem cria.
    def form_not_needed?
      !params[:scope].start_with?("[") &&
        !main_form_controller.active_scaffold_config.model.authorized_for?(crud_type: :create)
    end

    # O caminho tem parte, e o que o formulario enviou ao longo dele sao
    # conjuntos de campos. O que ele nao enviou fica para depois: a linha pode
    # estar no banco.
    def scope_in_form?(scope)
      return false unless scope.is_a?(String) && scope_parts(scope).any?

      sent = params[:record] || params[:search]
      scope_parts(scope).each do |part|
        break unless sent.respond_to?(:key?)
        sent = sent[part]
      end
      sent.nil? || sent.respond_to?(:key?)
    end

    # Como a gem le o scope ao procurar a linha no envio.
    def scope_parts(scope)
      scope.delete("[").split("]")
    end

    # Na colecao, a parte seguinte e o id da linha: o do banco, ou o provisorio
    # da linha nova, que a gem guarda em @new_records.
    def record_in_scope(record, association, parts)
      associated = record.public_send(association.name)
      return associated unless association.collection?

      id = parts.shift.to_i
      associated.find { |child| child.id == id } || @new_records&.dig(association.klass, id.to_s)
    end

    def readable_in_scope?(record)
      return true if record.id.nil?

      stored = record.new_record? ? record.class.unscoped.find_by(id: record.id) : record
      stored.nil? || stored.authorized_for?(crud_type: :read)
    end
end

ActiveScaffold::Actions::Core.prepend(ActiveScaffoldRenderFieldScope)
