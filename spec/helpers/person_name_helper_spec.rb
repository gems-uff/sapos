# frozen_string_literal: true

require "spec_helper"
require "rails_helper"

RSpec.describe PersonNameHelper do
  def normalize(name) = described_class.normalize_name_case(name)

  describe "casos de normalização" do
    it "partícula simples" do
      nome = "MARIA DA SILVA"
      esperado = "Maria da Silva"
      expect(normalize(nome)).to eq(esperado)
    end
    it "partícula plural + sufixo" do
      nome = "JOAO CARLOS DOS SANTOS JUNIOR"
      esperado = "Joao Carlos dos Santos Junior"
      expect(normalize(nome)).to eq(esperado)
    end
    it "acentos maiúsculos + sufixo" do
      nome = "JOSÉ DA CONCEIÇÃO NETO"
      esperado = "José da Conceição Neto"
      expect(normalize(nome)).to eq(esperado)
    end
    it "conjunção 'e' como partícula" do
      nome = "ANA MARIA DE OLIVEIRA E SOUZA"
      esperado = "Ana Maria de Oliveira e Souza"
      expect(normalize(nome)).to eq(esperado)
    end
    it "partícula na primeira posição não minúsculiza" do
      nome = "DA SILVA JOAO"
      esperado = "Da Silva Joao"
      expect(normalize(nome)).to eq(esperado)
    end
    it "partícula árabe não entra na lista de minúsculas" do
      nome = "PEDRO EL AMIN"
      esperado = "Pedro El Amin"
      expect(normalize(nome)).to eq(esperado)
    end
    it "apóstrofo" do
      nome = "LUIZA D'ÁVILA SANT'ANNA"
      esperado = "Luiza D'Ávila Sant'Anna"
      expect(normalize(nome)).to eq(esperado)
    end
    it "hífen" do
      nome = "ANA-MARIA GOMES"
      esperado = "Ana-Maria Gomes"
      expect(normalize(nome)).to eq(esperado)
    end
    it "caixa mista não é alterada" do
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
