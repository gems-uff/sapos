# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A matriz HTTP (spec/support/http_matrix.rb) roda por grupo de perfis e por
# menu, um arquivo cada. A rota só entra na matriz pelo menu do controller:
# controller novo sem menu sairia dela calado, e é aqui que ele aparece. O
# visitante e o desconhecido percorrem todas as rotas em
# spec/requests/route_authorization_spec.rb.
#
# O arquivo inclui o menu inteiro ou um controller por linha, e cada exemplo
# confere as linhas dele no baseline do menu. Nada disso deixa rota de fora
# porque aqui se cobra a cadeia inteira: todo controller com rota está num
# menu, todo controller do menu tem a sua inclusão no arquivo, e o baseline tem
# uma linha por rota do menu, nem a mais nem a menos.
RSpec.describe "Matriz HTTP: menus" do
  let(:controllers) { RouteProbe.routes.map(&:controller).uniq }
  let(:listados) { HttpMatrix::MENUS.values.flatten }

  it "põe cada controller com rota em um menu" do
    sem_menu = controllers - listados
    expect(sem_menu).to be_empty,
      "controllers sem menu em HttpMatrix::MENUS (o da tela que os abre, ou fora_do_menu): #{sem_menu.join(', ')}"
  end

  it "não põe um controller em dois menus" do
    repetidos = listados.tally.select { |_, vezes| vezes > 1 }.keys
    expect(repetidos).to be_empty
  end

  it "não lista controller sem rota" do
    expect(listados - controllers).to be_empty
  end

  it "tem um arquivo por grupo de perfis e menu" do
    esperados = HttpMatrix::GRUPOS.keys.product(HttpMatrix::MENUS.keys).map do |grupo, menu|
      "#{grupo}/#{menu}_spec.rb"
    end
    pasta = Rails.root.join("spec/requests/matriz_http")
    existentes = Dir.glob("*/*_spec.rb", base: pasta)
    expect(existentes).to match_array(esperados)
  end

  INCLUSAO = /^\s*it_behaves_like "matriz HTTP", "([^"]+)", "([^"]+)"(?:, "([^"]+)")?\s*$/

  HttpMatrix::GRUPOS.keys.product(HttpMatrix::MENUS.keys).each do |grupo, menu|
    describe "#{grupo}/#{menu}" do
      let(:inclusoes) { Rails.root.join("spec/requests/matriz_http/#{grupo}/#{menu}_spec.rb").read.scan(INCLUSAO) }

      it "inclui o menu inteiro, ou cada controller do menu uma vez" do
        expect(inclusoes.map { |g, m, _| [g, m] }.uniq).to eq([[grupo, menu]])

        controllers = inclusoes.map(&:last)
        next if controllers == [nil]

        expect(controllers).to match_array(HttpMatrix::MENUS.fetch(menu))
      end

      it "tem no baseline uma linha por rota do menu, na ordem das rotas" do
        baseline = Rails.root.join("spec/goldens/matriz_http/#{grupo}/#{menu}.txt").read
        rotas = HttpMatrix.rotas_do_menu(menu).map(&:to_s)

        expect(baseline.lines.map { |linha| linha.split(" | ", 2).first }).to eq(rotas)
      end
    end
  end
end
