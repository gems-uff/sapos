# frozen_string_literal: true

require "spec_helper"
require "rails_helper"

RSpec.describe PersonNameHelper do
  def normalize(name) = described_class.normalize_name_case(name)

  describe "casos de normalizacao" do
    it "particula simples" do
      nome = "MARIA DA SILVA"
      esperado = "Maria da Silva"
      expect(normalize(nome)).to eq(esperado)
    end
    it "particula plural + sufixo" do
      nome = "JOAO CARLOS DOS SANTOS JUNIOR"
      esperado = "Joao Carlos dos Santos Junior"
      expect(normalize(nome)).to eq(esperado)
    end
    it "acentos maiusculos + sufixo" do
      nome = "JOSÉ DA CONCEIÇÃO NETO"
      esperado = "José da Conceição Neto"
      expect(normalize(nome)).to eq(esperado)
    end
    it "conjuncao 'e' como particula" do
      nome = "ANA MARIA DE OLIVEIRA E SOUZA"
      esperado = "Ana Maria de Oliveira e Souza"
      expect(normalize(nome)).to eq(esperado)
    end
    it "particula na primeira posicao nao minusculiza" do
      nome = "DA SILVA JOAO"
      esperado = "Da Silva Joao"
      expect(normalize(nome)).to eq(esperado)
    end
    it "particula arabe nao entra na lista de minusculas" do
      nome = "PEDRO EL AMIN"
      esperado = "Pedro El Amin"
      expect(normalize(nome)).to eq(esperado)
    end
    it "apostrofo" do
      nome = "LUIZA D'ÁVILA SANT'ANNA"
      esperado = "Luiza D'Ávila Sant'Anna"
      expect(normalize(nome)).to eq(esperado)
    end
    it "hifen" do
      nome = "ANA-MARIA GOMES"
      esperado = "Ana-Maria Gomes"
      expect(normalize(nome)).to eq(esperado)
    end
    it "caixa mista nao e alterada" do
      nome = "Maria da Silva"
      esperado = "Maria da Silva"
      expect(normalize(nome)).to eq(esperado)
    end
  end

  it "não mexe em caixa mista" do
    expect(normalize("Maria da Silva")).to eq("Maria da Silva")
    expect(normalize("Ronald McDonald")).to eq("Ronald McDonald")
    expect(normalize("MARIA da SILVA")).to eq("MARIA da SILVA")
  end

  it "devolve intacto o que não tem letra" do
    expect(normalize("")).to eq("")
    expect(normalize("12345")).to eq("12345")
    expect(normalize(nil)).to be_nil
  end

  it "é idempotente" do
    once = normalize("LUIZA D'ÁVILA DA SILVA JR.")
    expect(normalize(once)).to eq(once)
  end
end
