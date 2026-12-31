#!/usr/bin/env ruby
# frozen_string_literal: true

# Baixa as rotas que retornam binario (PDF/XLSX) e as prepara para comparacao.
# Faz login pelo Selenium apenas para obter o cookie de sessao; os downloads vao
# por HTTP direto, porque o Chrome renderizaria o PDF em vez de entrega-lo.
#
# PDF  -> convertido em PNG por pagina (ImageMagick), para diff de pixel.
# XLSX -> descompactado, porque e um zip de XML; o diff e feito no XML.
#
# Uso:
#   set -a; source ~/.sapos_staging_env; set +a
#   ruby capture_binary.rb <dir_saida> [arquivo_rotas] [--tempo-limite=<segundos>]
#
# --tempo-limite: quanto cada rota pode ficar sem responder antes de sair como
# ERRO (padrao 300). Use o mesmo nos dois lados; o captura.json o registra.
#
# <dir_saida> nao pode ter conteudo: a captura nunca escreve por cima de outra.
# Para recapturar algumas rotas, capture so elas numa pasta ao lado e passe as
# duas ao compare_binary.rb (ver formato_da_captura.rb).

require "selenium-webdriver"
require_relative "navegador"
require_relative "formato_da_captura"
require "net/http"
require "uri"
require "json"
require "fileutils"
require "digest"

def env!(name)
  v = ENV[name]
  abort "Variavel #{name} nao definida." if v.nil? || v.empty?
  v
end

BASE = env!("SAPOS_STAGING_URL").sub(%r{/\z}, "")
USER = env!("SAPOS_STAGING_USER")
PASS = env!("SAPOS_STAGING_PASS")

out_dir, routes_file, opcoes = ler_argumentos(ARGV, { "--tempo-limite" => :inteiro, "--force" => nil },
  "uso: ruby capture_binary.rb <dir_saida> [arquivo_rotas] [--tempo-limite=<segundos>]")
routes_file ||= File.join(__dir__, "routes_binary.txt")
TEMPO_LIMITE = opcoes.fetch("--tempo-limite", 300)

if !BASE.include?("staging") && !opcoes.key?("--force")
  abort "A URL (#{BASE}) nao contem 'staging'. Se for intencional, use --force."
end

routes = File.readlines(routes_file, chomp: true)
             .map(&:strip)
             .reject { |r| r.empty? || r.start_with?("#") }
             .uniq

# A pasta fica reservada antes do navegador; a que ja tem conteudo aborta aqui.
saida = SaidaDaCaptura.new(out_dir, routes, "results_binary.json", TEMPO_LIMITE)

def slug(route)
  route.sub(%r{\A/}, "").gsub(%r{[/.]}, "_")
end

driver = novo_driver(logs: false)
wait = Selenium::WebDriver::Wait.new(timeout: 60)

cookie_header = nil
begin
  driver.navigate.to("#{BASE}/users/sign_in")
  wait.until { driver.find_element(id: "user_email") }
  versao = versao_no_ar(driver)
  driver.find_element(id: "user_email").send_keys(USER)
  f = driver.find_element(id: "user_password")
  f.send_keys(PASS)
  f.submit
  begin
    wait.until { !driver.current_url.include?("sign_in") }
  rescue Selenium::WebDriver::Error::TimeoutError
    reason = (driver.find_element(id: "error_login").text rescue "(sem mensagem)")
    abort "Login recusado para #{USER}. Mensagem da aplicacao: #{reason}"
  end
  cookie_header = driver.manage.all_cookies
                        .map { |c| "#{c[:name]}=#{c[:value]}" }.join("; ")
  puts "login ok; sessao capturada"
ensure
  driver&.quit
end

saida.comecar(%w[raw pages], VERSAO_TXT => "#{versao}\n")

results = []
routes.each_with_index do |route, i|
  started = Time.now
  uri = URI.parse("#{BASE}#{route}")
  res = nil
  error = nil
  begin
    # Segue redirecionamento: varias rotas de PDF respondem 302 para a variante
    # com tipo de assinatura.
    5.times do
      req = Net::HTTP::Get.new(uri)
      req["Cookie"] = cookie_header
      req["Accept"] = "*/*"
      res = Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https") do |http|
        http.read_timeout = TEMPO_LIMITE
        http.max_retries = 0 # o padrao repete o GET que estourou, e dobra a espera
        http.request(req)
      end
      break unless res.is_a?(Net::HTTPRedirection) && res["location"]
      uri = URI.join(uri, res["location"])
    end
  rescue StandardError => e
    # Uma rota lenta nao pode derrubar a coleta inteira.
    error = "#{e.class}: #{e.message.lines.first&.strip}"
  end
  elapsed = ((Time.now - started) * 1000).round

  # Pelo erro, e nao pela falta de resposta: quando o destino de um
  # redirecionamento cai, res ainda e o 302.
  if error
    results << { route: route, status: nil, ms: elapsed, error: error,
                 kind: nil, bytes: 0, artifacts: 0, sha: nil }
    saida.gravar(results)
    puts format("[%2d/%2d] %-50s ERRO %s", i + 1, routes.size, route, error)
    next
  end

  name = slug(route)
  body = res.body.to_s
  ctype = res["content-type"].to_s
  ext = if ctype.include?("pdf") then "pdf"
        elsif ctype.include?("spreadsheet") || ctype.include?("xlsx") then "xlsx"
        else "bin"
        end
  path = File.join(out_dir, "raw", "#{name}.#{ext}")
  File.binwrite(path, body)

  pages = 0
  if ext == "pdf" && res.code == "200"
    dir = File.join(out_dir, "pages", name)
    FileUtils.mkdir_p(dir)
    # -density fixo garante que as duas execucoes rasterizem igual
    system("magick", "-density", "100", path, File.join(dir, "p-%03d.png"), out: File::NULL, err: File::NULL)
    pages = Dir.glob("*.png", base: dir).size # base:, porque a query do nome pode ter [ ]
  elsif ext == "xlsx" && res.code == "200"
    dir = File.join(out_dir, "pages", name)
    FileUtils.mkdir_p(dir)
    system("unzip", "-o", "-q", path, "-d", dir, out: File::NULL, err: File::NULL)
    pages = Dir.glob("**/*", base: dir).count { |f| File.file?(File.join(dir, f)) }
  end

  results << {
    route: route, status: res.code.to_i, ms: elapsed, content_type: ctype, final_url: uri.to_s,
    bytes: body.bytesize, kind: ext, artifacts: pages,
    sha: Digest::SHA256.hexdigest(body)[0, 16]
  }
  saida.gravar(results)
  puts format("[%2d/%2d] %-50s %s %-5s %7d bytes  %s",
              i + 1, routes.size, route, caiu_no_login?(route, uri) ? "LOGIN" : res.code, ext, body.bytesize,
              pages.positive? ? "#{pages} artefatos" : "")
end

saida.concluir
puts "\nsaida em #{out_dir}/ (raw/, pages/, results_binary.json)"
