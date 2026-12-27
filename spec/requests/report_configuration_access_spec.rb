# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A configuração de documentos define o cabeçalho e o tipo de assinatura de
# todo PDF que o SAPOS gera, e a de maior prioridade vale para os documentos
# marcados nela: quem cria uma muda os documentos de todos. Só o administrador
# a acessa; a coordenação e a secretaria não leem nem escrevem.
#
# A recusa se julga pelo banco e pela exceção do cancancan. Só o banco não
# basta: o active_scaffold busca o registro entre os que o papel pode ler, e
# quem não lê recebe "não encontrado" mesmo que o Ability deixe gravar.
RSpec.describe "Acesso à configuração de documentos", type: :request do
  def valores(**outros)
    {
      name: "Outra", text: "Cabeçalho trocado", order: 99, x: 10, y: 20, scale: 1,
      signature_type: "no_signature", use_at_report: "1"
    }.merge(outros)
  end

  # Fora de IP local a recusa sobe como exceção (ver RouteProbe::REMOTE_ADDR).
  def desfecho(verbo, caminho, **opcoes)
    process(verbo, caminho, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }, **opcoes)
    :passou
  rescue CanCan::AccessDenied
    :negado
  rescue ActiveRecord::RecordNotFound
    :nao_encontrado
  end

  def entrar(papel)
    sign_in create_confirmed_user([FactoryBot.create(papel)], "#{papel}@ic.uff.br", "Usuario")
  end

  before(:each) do
    @config = ReportConfiguration.create!(
      name: "Oficial", text: "Cabeçalho oficial", order: 1, x: 10, y: 20, scale: 1, use_at_report: true
    )
  end

  # Cada pedido: verbo, caminho e parâmetros.
  leituras = {
    "lista" => ->(_) { [:get, report_configurations_path] },
    "mostra" => ->(config) { [:get, report_configuration_path(config)] },
    "abre o formulário de criação" => ->(_) { [:get, new_report_configuration_path] },
    "abre o formulário de edição" => ->(config) { [:get, edit_report_configuration_path(config)] },
    "baixa o logo" => ->(config) { [:get, logo_report_configuration_path(config)] },
    "visualiza o PDF de amostra" => lambda do |config|
      [:post, preview_report_configurations_path(format: :pdf), { record_id: config.id, record: valores }]
    end,
  }
  escritas = {
    "cria" => ->(_) { [:post, report_configurations_path, { record: valores }] },
    "altera por PATCH" => ->(config) { [:patch, report_configuration_path(config), { record: valores }] },
    "altera por PUT" => ->(config) { [:put, report_configuration_path(config), { record: valores }] },
    "duplica" => ->(config) { [:post, duplicate_report_configuration_path(config)] },
    "apaga" => ->(config) { [:delete, report_configuration_path(config)] },
  }

  def pedir(pedido, **opcoes)
    verbo, caminho, params = instance_exec(@config, &pedido)
    desfecho(verbo, caminho, params: params || {}, **opcoes)
  end

  def gravadas
    ReportConfiguration.order(:id).map(&:attributes)
  end

  { "secretaria" => :role_secretaria, "coordenação" => :role_coordenacao }.each do |nome, papel|
    context "pela #{nome}" do
      before(:each) { entrar(papel) }

      leituras.each do |acao, pedido|
        it "não #{acao}" do
          expect(pedir(pedido)).to eq(:negado)
        end
      end

      escritas.each do |acao, pedido|
        [false, true].each do |xhr|
          it "não #{acao}#{" pelo formulário da tela (AJAX)" if xhr}" do
            resultado = nil

            expect { resultado = pedir(pedido, xhr: xhr) }.not_to change { gravadas }
            expect(resultado).to eq(:negado)
          end
        end
      end
    end
  end

  # Controle: os mesmos pedidos, pelo administrador, abrem e gravam.
  context "pelo administrador" do
    before(:each) { entrar(:role_administrador) }

    leituras.each do |acao, pedido|
      it acao do
        expect(pedir(pedido)).to eq(:passou)
        expect(response).to have_http_status(:ok)
      end
    end

    escritas.each do |acao, pedido|
      it acao do
        resultado = nil

        expect { resultado = pedir(pedido) }.to change { gravadas }
        expect(resultado).to eq(:passou)
      end
    end
  end

  # Controle: não acessar a configuração não tira da secretaria os documentos
  # que saem com ela.
  it "a secretaria continua gerando o PDF com o cabeçalho configurado" do
    entrar(:role_secretaria)

    get to_pdf_enrollments_path(format: :pdf)

    expect(response.media_type).to eq("application/pdf")
    texto = PDF::Reader.new(StringIO.new(response.body)).pages.map(&:text).join
    expect(texto).to include("Cabeçalho oficial")
  end
end
