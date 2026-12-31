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
#   captura.json  rotas pedidas, tempo limite por rota, inicio, fim, e se terminou
#   versao.txt    a versao que estava no ar, lida da tela de login (vazio = a
#                 tela nao mostrou)

require "fileutils"
require "json"
require "pathname"
require "time"

CAPTURA_JSON = "captura.json"
VERSAO_TXT = "versao.txt"

# A versao do cabecalho, que ja aparece antes da autenticacao. Nil se a pagina
# aberta nao a mostra: sem versao, o cabecalho sai "Versao | Creditos", e o "|"
# nao e versao.
def versao_no_ar(driver)
  versao = driver.execute_script("return document.body ? document.body.innerText : ''").to_s[/Vers[aã]o\s+([^\s|]+)/, 1]
  warn "AVISO: versao nao encontrada na tela de login; o comparador nao podera conferi-la." if versao.nil?
  versao
end

# A tela de login responde 200, entao so a URL final a denuncia. Duas rotas
# terminam nela por desenho; as demais do Devise (/users/profile, por exemplo)
# exigem sessao como qualquer outra.
def caiu_no_login?(rota, url_final)
  url_final.to_s.include?("/users/sign_in") && !["/users/sign_in", "/users/sign_out"].include?(rota)
end

# Separa a linha de comando da captura, em qualquer ordem: [pasta, arquivo de
# rotas, { "--role" => "Aluno", ... }]. `aceitas`: opcao => :inteiro, :texto ou
# nil (sem valor). Aborta no que nao reconhece: opcao ignorada calada captura
# outra coisa e parece ter funcionado.
def ler_argumentos(argumentos, aceitas, uso)
  opcoes, posicionais = argumentos.partition { |a| a.start_with?("-") }
  valores = opcoes.to_h do |opcao|
    nome, valor = opcao.split("=", 2)
    vale = aceitas.key?(nome) && case aceitas[nome]
                                 when :inteiro then valor.to_s.match?(/\A[1-9]\d*\z/)
                                 when :texto then !valor.to_s.empty?
                                 else valor.nil?
                                 end
    abort "opcao nao reconhecida ou sem valor valido: #{opcao}\n#{uso}" unless vale
    [nome, aceitas[nome] == :inteiro ? valor.to_i : valor]
  end
  abort uso unless posicionais.size.between?(1, 2)
  [*posicionais.first(2), *([nil] * (2 - posicionais.size)), valores]
end

class SaidaDaCaptura
  # Reserva a pasta, ou aborta sem escrever. Chame depois de conferir os
  # argumentos e antes de abrir o navegador.
  def initialize(dir, rotas, resultados, tempo_limite)
    abort "Nenhuma rota na lista." if rotas.empty?
    @dir = dir
    @resultados = resultados
    @captura = { rotas: rotas, tempo_limite_s: tempo_limite, inicio: Time.now.iso8601, fim: nil, terminou: false }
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
      # Da mais funda para a de cima, na ordem em que devolver as apaga.
      @criadas = Pathname(@dir).ascend.take_while { |pasta| !pasta.exist? }
      FileUtils.mkdir_p(@dir)
      recusar if Dir.children(@dir).any?
      File.open(File.join(@dir, CAPTURA_JSON), File::WRONLY | File::CREAT | File::EXCL) do |f|
        f.write(JSON.pretty_generate(@captura))
      end
    rescue Errno::EEXIST, Errno::ENOTDIR
      recusar if File.directory?(@dir)
      abort "#{@dir} nao pode ser a pasta de saida: ha um arquivo ou um link quebrado no caminho. Use outra pasta."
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
      @criadas.each { |pasta| Dir.rmdir(pasta) }
    rescue SystemCallError
      nil # a pasta deixou de estar vazia: outra execucao a ocupou
    end

    def gravar_json(nome, dados)
      destino = File.join(@dir, nome)
      File.write("#{destino}.tmp", JSON.pretty_generate(dados))
      File.rename("#{destino}.tmp", destino)
    end
end

# As pastas de um lado da comparacao ("antes" ou "depois"), ja conferidas.
class LadoDaComparacao
  Pasta = Struct.new(:dir, :rotulo, :captura, :rotas, :identidade) do
    def pedidas = captura ? captura["rotas"] : rotas.keys
    def interrompida? = !captura.nil? && !captura["terminou"]
    def faltam = pedidas - rotas.keys
    def pediu?(rota) = rotas.key?(rota) || pedidas.include?(rota)
  end

  # rotas: rota => entrada do JSON que vale, com "pasta" (o diretorio dela)
  attr_reader :nome, :rotas

  # `identidade`: os arquivos que tem de ser iguais em todas as pastas do lado.
  def initialize(nome, argumento, resultados, identidade)
    @nome = nome
    dirs = Dir.exist?(argumento) || argumento.empty? ? [argumento] : argumento.split(",", -1)
    rotulos = dirs.map { |d| File.basename(d) }
    rotulos = dirs if rotulos.uniq.size < dirs.size
    @pastas = dirs.zip(rotulos).map { |dir, rotulo| ler(dir, rotulo, resultados, identidade) }
    conferir_identidade(identidade)
    conferir_interrupcao
    @rotas = @pastas.map(&:rotas).reduce(:merge)
  end

  def recapturadas = @pastas.drop(1).flat_map { |p| p.pedidas | p.rotas.keys }.uniq

  def nao_capturada?(rota) = !rotas.key?(rota) && @pastas.any? { |p| p.pedidas.include?(rota) }

  def vale_recaptura?(rota) = rotas.key?(rota) && rotas[rota]["pasta"] != @pastas.first.dir

  # Recaptura e a rota pedida de novo depois de capturada, mesmo que a nova
  # captura tenha parado antes dela. A que a base nao chegou a capturar, e so uma
  # pasta seguinte tem, e captura comum.
  def refeita?(rota)
    @pastas.drop_while { |p| !p.rotas.key?(rota) }.count { |p| p.pediu?(rota) } > 1
  end

  def completada?(rota) = rotas.key?(rota) && !@pastas.first.rotas.key?(rota)

  # A rota em cada pasta que a pediu, e qual valeu.
  def versoes(rota)
    @pastas.filter_map do |p|
      entrada = p.rotas[rota]
      next unless p.pediu?(rota)
      texto = entrada ? self.class.descrever(entrada) : "nao capturada"
      vale = self.class.problema(entrada) ? " (vale, com problema)" : " (vale)" if entrada && entrada.equal?(rotas[rota])
      "#{p.rotulo} = #{texto}#{vale}"
    end.join(" | ")
  end

  def situacao(rota)
    return "#{nome} #{nao_capturada?(rota) ? "nao capturada" : "nao pedida"}" unless rotas.key?(rota)
    pasta = @pastas.find { |p| p.dir == rotas[rota]["pasta"] }
    "#{nome} #{pasta.rotulo} = #{self.class.descrever(rotas[rota])}"
  end

  def pedidas = @pastas.flat_map(&:pedidas).uniq

  def mostrar_recapturas
    return if recapturadas.empty?
    puts "RECAPTURADAS no #{nome}: #{recapturadas.size}"
    recapturadas.each { |rota| puts "   #{rota}: #{"completada, a base nao a tinha: " if completada?(rota)}#{versoes(rota)}" }
    puts
  end

  # Por que a captura da rota nao serve de evidencia; nil quando serve.
  def self.problema(entrada)
    if entrada["error"] then "ERRO #{entrada["error"]}"
    elsif caiu_no_login?(entrada["route"], entrada["final_url"]) then "tela de login"
    elsif entrada["status"] != 200 then "HTTP #{entrada["status"] || "?"}"
    elsif entrada["imagens_pendentes"].to_i.positive? then "#{entrada["imagens_pendentes"]} imagem(ns) pendente(s)"
    elsif entrada["artifacts"] == 0 then "HTTP 200 com 0 artefatos"
    end
  end

  def self.descrever(entrada)
    falhas = entrada["broken_requests"].to_i + entrada["failed_requests"].to_i
    problema(entrada) ||
      "HTTP 200#{", #{entrada["artifacts"]} artefatos" if entrada["artifacts"]}" \
      "#{", #{falhas} requisicao(oes) com falha" if falhas.positive?}"
  end

  # Le os dois lados da linha de comando, diz de onde veio cada rota recapturada
  # e tira da comparacao as que nao tem o que comparar. Devolve os dois lados. Com
  # uma pasta por lado, as duas terminadas, nao imprime nada.
  def self.ler_os_dois(args, resultados, identidade)
    if args.size != 2
      abort "uso: ruby #{File.basename($PROGRAM_NAME)} <dir_antes>[,<dir_antes_r1>...] <dir_depois>[,<dir_depois_r1>...]\n" \
            "     (as pastas do mesmo lado vao separadas por virgula, sem espaco)"
    end
    lados = %w[antes depois].zip(args).map { |nome, arg| new(nome, arg, resultados, identidade) }
    lados.each(&:mostrar_recapturas)
    separar_nao_comparadas(*lados)
    avisar_tempo_limite(*lados)
    lados
  end

  # Sai da comparacao a rota refeita que continua sem captura boa, e a que uma
  # pasta seguinte pediu ou trouxe e falta num lado. A captura unica com erro, da
  # base ou de quem a completou, continua comparada: o status dela aparecer
  # diferente entre os lados e o sinal que se procura.
  def self.separar_nao_comparadas(antes, depois)
    pares = [[antes, depois], [depois, antes]]
    rotas = [antes, depois].flat_map { |l| l.rotas.keys | l.pedidas }.uniq.select do |rota|
      pares.any? do |lado, outro|
        lado.nao_capturada?(rota) ||
          (lado.refeita?(rota) && problema(lado.rotas[rota])) ||
          (lado.vale_recaptura?(rota) && !outro.rotas.key?(rota))
      end
    end
    return if rotas.empty?
    puts "NAO COMPARADAS: #{rotas.size}"
    rotas.each { |rota| puts "   #{rota}: #{antes.situacao(rota)}; #{depois.situacao(rota)}" }
    puts
    rotas.each { |rota| [antes, depois].each { |lado| lado.rotas.delete(rota) } }
  end

  # Limites diferentes fazem a rota lenta sair com erro num lado so, e isso parece
  # regressao. Captura antiga nao registra o limite, e nao e avisada.
  def self.avisar_tempo_limite(antes, depois)
    diferentes = (antes.rotas.keys & depois.rotas.keys).filter_map do |rota|
      limites = [antes, depois].map { |lado| lado.rotas[rota]["tempo_limite_s"] }
      "#{rota} (antes #{limites[0]} s, depois #{limites[1]} s)" if limites.all? && limites.uniq.size > 1
    end
    return if diferentes.empty?

    warn "AVISO: tempo limite diferente entre os lados em #{diferentes.size} rota(s): " \
         "#{diferentes.first(5).join(", ")}#{", ..." if diferentes.size > 5}. Recapture com o mesmo --tempo-limite."
  end

  private
    def ler(dir, rotulo, resultados, identidade)
      abort "#{nome}: a pasta #{dir.inspect} nao existe." unless Dir.exist?(dir)
      captura = ler_captura(dir)
      arquivo = File.join(dir, resultados)
      # Sem o JSON de resultados: interrompida antes da primeira rota, ou outra coisa.
      abort "#{nome}: #{dir} nao tem #{resultados}; nao e uma captura." unless File.exist?(arquivo) || (captura && !captura["terminou"])
      entradas = File.exist?(arquivo) ? JSON.parse(File.read(arquivo)) : []
      rotas = entradas.to_h { |r| [r["route"], r.merge("pasta" => dir, "tempo_limite_s" => captura&.fetch("tempo_limite_s", nil))] }
      Pasta.new(dir, rotulo, captura, rotas, identidade.to_h { |nome_arq| [nome_arq, primeira_linha(dir, nome_arq)] })
    end

    def ler_captura(dir)
      arquivo = File.join(dir, CAPTURA_JSON)
      File.exist?(arquivo) ? JSON.parse(File.read(arquivo)) : nil
    rescue JSON::ParserError
      abort "#{nome}: #{arquivo} esta ilegivel; a captura foi interrompida ao comecar. Capture de novo em outra pasta."
    end

    # Nil quando nao ha o que conferir: arquivo ausente ou vazio.
    def primeira_linha(dir, arquivo)
      caminho = File.join(dir, arquivo)
      linha = File.exist?(caminho) ? File.read(caminho).lines.first.to_s.strip : ""
      linha.empty? ? nil : linha
    end

    def conferir_identidade(identidade)
      @pastas.each do |p|
        faltam = [*(CAPTURA_JSON if p.captura.nil?), *identidade.select { |arq| p.identidade[arq].nil? }]
        next if faltam.empty?
        warn "AVISO: #{nome}: #{p.rotulo} sem #{faltam.join(", ")} (captura antiga?). NAO conferido: " \
             "#{faltam.map { |arq| arq == CAPTURA_JSON ? "se a captura terminou" : File.basename(arq, ".txt") }.join(", ")}."
      end
      identidade.each do |arq|
        valores = @pastas.filter_map { |p| [p.rotulo, p.identidade[arq]] if p.identidade[arq] }
        next if valores.map(&:last).uniq.size <= 1
        abort "#{nome}: as pastas diferem em #{File.basename(arq, ".txt")}: " \
              "#{valores.map { |rotulo, valor| "#{rotulo} = #{valor}" }.join("; ")}. Recapture nas mesmas condicoes da base."
      end
    end

    def conferir_interrupcao
      @pastas.select(&:interrompida?).each do |p|
        warn "AVISO: #{nome}: #{p.rotulo} foi interrompida; faltam nela #{p.faltam.size} de #{p.pedidas.size} rota(s)."
      end
      base, *seguintes = @pastas
      return unless base.interrompida?
      descobertas = base.faltam - seguintes.flat_map { |p| p.rotas.keys }
      return if descobertas.empty?
      abort "#{nome}: a captura de base (#{base.rotulo}) nao terminou, e nenhuma pasta seguinte tem: " \
            "#{descobertas.join(", ")}. Capture-as numa pasta ao lado e passe as duas, separadas por virgula."
    end
end
