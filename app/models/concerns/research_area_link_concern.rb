# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Ligação de um dono (professor ou disciplina) com uma área de pesquisa. A
# linha de pesquisa do dono tem de ser de uma área dele (verify_area, na
# ligação com a linha), então a ligação com a área não sai nem muda enquanto
# houver linha que dependa dela.
module ResearchAreaLinkConcern
  extend ActiveSupport::Concern

  included do
    class_attribute :research_area_owner, instance_writer: false

    # Ligado pelo formulário que tira a ligação e confere as linhas no fim do
    # envio (ResearchAreaRemovalConcern).
    attr_accessor :research_lines_checked_by_form

    validate :keep_area_of_research_lines, on: :update, if: :research_area_link_changed?
    # Quem exclui o dono ou a área inteira leva as linhas junto.
    before_destroy -> { keep_area_of_research_lines || throw(:abort) },
      unless: -> { destroyed_by_association || research_lines_checked_by_form }
  end

  class_methods do
    def research_area_of(owner)
      self.research_area_owner = owner
    end
  end

  # Acusa em +target+ as linhas que ficam sem área com a saída ou a mudança
  # desta ligação. Devolve se não há nenhuma.
  def keep_area_of_research_lines(target = errors)
    owner = stored_owner
    lines = research_lines_without_area(owner)
    return true if lines.empty?

    target.add(:base, :research_area_in_use,
      area: ResearchArea.find_by(id: research_area_id_in_database)&.name,
      owner: owner.name_in_database, lines: lines.map(&:name).sort.to_sentence)
    false
  end

  private
    def owner_key
      "#{research_area_owner}_id"
    end

    def research_area_link_changed?
      research_area_id_changed? || attribute_changed?(owner_key)
    end

    # O dono em memória é o que está no formulário, com o que veio no envio; o
    # que está sendo trocado por outro só existe no banco.
    def stored_owner
      return public_send(research_area_owner) unless attribute_changed?(owner_key)

      self.class.reflect_on_association(research_area_owner).klass
        .find_by(id: attribute_in_database(owner_key))
    end

    def research_lines_without_area(owner)
      return [] if owner.nil? || other_link_with_area?(owner)

      owner.public_send(:"#{research_area_owner}_research_lines")
        .filter_map(&:research_line)
        .select { |line| line.research_area_id == research_area_id_in_database }
    end

    # Outra ligação do dono com a mesma área: repetida no banco, ou criada no
    # mesmo envio pelo formulário do dono ou da área.
    def other_link_with_area?(owner)
      links = :"#{research_area_owner}_research_areas"
      siblings = owner.public_send(links).to_a
      siblings += research_area.association(links).target if research_area
      siblings.any? do |link|
        link.id != id && link[owner_key] == owner.id &&
          link.research_area_id == research_area_id_in_database
      end
    end
end
