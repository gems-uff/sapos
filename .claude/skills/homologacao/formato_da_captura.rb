# frozen_string_literal: true

# O formato das pastas de captura, num lugar so: SaidaDaCaptura escreve (o
# capture_html.rb e o capture_binary.rb), LadoDaComparacao le (o compare_html.rb
# e o compare_binary.rb).
#
# A captura so escreve em pasta que ela mesma criou, ou que estava vazia.
# Recapturar e capturar de novo em pasta nova ao lado, e o comparador recebe as
# pastas do mesmo lado em ordem, separadas por virgula: para cada rota vale a
# ultima que a tem.
#
# Alem do que cada script grava, toda pasta tem:
#   captura.json  rotas pedidas, inicio, fim, e se terminou
#   versao.txt    a versao que estava no ar, lida da tela de login (vazio = a
#                 tela nao mostrou)

require "fileutils"
require "json"
require "time"

CAPTURA_JSON = "captura.json"
VERSAO_TXT = "versao.txt"

# A versao do cabecalho, que ja aparece antes da autenticacao. Nil se a pagina
# aberta nao a mostra.
def versao_no_ar(driver)
  versao = driver.execute_script("return document.body ? document.body.innerText : ''").to_s[/Vers[aã]o\s+(\S+)/, 1]
  warn "AVISO: versao nao encontrada na tela de login; o comparador nao podera conferi-la." if versao.nil?
  versao
end

# A tela de login responde 200, entao so a URL final a denuncia. Duas rotas
# terminam nela por desenho; as demais do Devise (/users/profile, por exemplo)
# exigem sessao como qualquer outra.
def caiu_no_login?(rota, url_final)
  url_final.to_s.include?("/users/sign_in") && !["/users/sign_in", "/users/sign_out"].include?(rota)
end

class SaidaDaCaptura
  # Reserva a pasta, ou aborta sem escrever. Chame depois de conferir os
  # argumentos e antes de abrir o navegador.
  def initialize(dir, rotas, resultados)
    abort "Nenhuma rota na lista." if rotas.empty?
    @dir = dir
    @resultados = resultados
    @captura = { rotas: rotas, inicio: Time.now.iso8601, fim: nil, terminou: false }
    reservar
    # Falha antes da primeira rota (login recusado, papel ausente, chromedriver)
    # devolve a pasta como estava, e o mesmo comando pode ser repetido.
    at_exit { devolver unless @comecou }
  end

  # `identificacao`: { "papel.txt" => "Administrador\n", ... }
  def comecar(subpastas, identificacao)
    @comecou = true
    subpastas.each { |nome| FileUtils.mkdir_p(File.join(@dir, nome)) }
    identificacao.each { |nome, texto| File.write(File.join(@dir, nome), texto) }
  end

  # A cada rota, depois dos arquivos dela: a execucao interrompida deixa legivel
  # o que ja foi feito.
  def gravar(resultados)
    gravar_json(@resultados, resultados)
  end

  def concluir
    gravar_json(CAPTURA_JSON, @captura.merge(fim: Time.now.iso8601, terminou: true))
  end

  private
    # O CREAT|EXCL decide entre duas execucoes que viram a pasta vazia ao mesmo
    # tempo: so uma cria o captura.json.
    def reservar
      recusar if File.exist?(@dir) && !File.directory?(@dir)
      @criada = !File.exist?(@dir)
      FileUtils.mkdir_p(@dir)
      recusar if Dir.children(@dir).any?
      File.open(File.join(@dir, CAPTURA_JSON), File::WRONLY | File::CREAT | File::EXCL) do |f|
        f.write(JSON.pretty_generate(@captura))
      end
    rescue Errno::EEXIST
      recusar
    rescue SystemCallError => e
      abort "Nao consegui criar a captura em #{@dir}: #{e.message}"
    end

    def recusar
      abort "#{@dir} ja existe e nao esta vazia. A captura nunca escreve por cima: use outra pasta.\n" \
            "Para refazer algumas rotas, capture so elas numa pasta ao lado (#{@dir.chomp("/")}_r1, por exemplo) " \
            "e passe as duas ao comparador, separadas por virgula."
    end

    def devolver
      File.delete(File.join(@dir, CAPTURA_JSON))
      Dir.rmdir(@dir) if @criada
    rescue SystemCallError
      nil # outra execucao ja ocupou a pasta
    end

    def gravar_json(nome, dados)
      destino = File.join(@dir, nome)
      File.write("#{destino}.tmp", JSON.pretty_generate(dados))
      File.rename("#{destino}.tmp", destino)
    end
end
