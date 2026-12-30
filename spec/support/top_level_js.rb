# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "strscan"

# Acha `let`, `const` e `class` no nível superior dos scripts que as views e os
# helpers escrevem. Não é um parser de JavaScript: acompanha chaves, parênteses
# e colchetes por fora de string, template literal, regex e comentário, que é o
# que decide se a declaração está solta. O que ele não consegue ler (aspas ou
# chave sem par) sai como Illegible em vez de passar por limpo.
#
# As tags do ERB e o #{} do Ruby viram espaço do mesmo tamanho, para que a
# posição continue valendo no arquivo; a que escreve valor vira um nome (_). A
# declaração que o próprio Ruby escreve (<%= "let x" %>) fica fora do alcance.
module TopLevelJs
  class Illegible < StandardError; end

  Declaration = Struct.new(:line, :keyword)

  ERB = /<%(?!%).*?%>/m
  SCRIPT = %r{<script\b([^>]*)>(.*?)</script>}mi
  JAVASCRIPT_TAG = /<%=\s*javascript_tag\b(?:(?!%>).)*\bdo\s*-?%>/m
  # As tags que abrem e fecham bloco do Ruby, para achar o end do javascript_tag.
  OPENS_BLOCK = /\A<%[-=]?\s*(?:if|unless|case|while|until|for|begin)\b|\bdo\s*(?:\|[^|]*\|)?\s*-?%>\z/
  CLOSES_BLOCK = /\A<%-?\s*end\b/
  # O script de outro tipo (modelo, JSON) não roda; o module tem escopo próprio.
  RUNS_AS_SCRIPT = %r{\A(?!.*\btype\s*=)|\btype\s*=\s*["']?(?:text|application)/(?:x-)?(?:java|ecma)script}mi

  # Os scripts de um arquivo, como [código, posição no arquivo].
  def self.scripts(path, source)
    case path
    when /\.js\.erb\z/ then [[blank_erb(source), 0]]
    when /\.erb\z/ then script_blocks(blank_erb(source)) + javascript_tags(source)
    when /\.rb\z/ then script_blocks(blank_ruby(source))
    else raise ArgumentError, "não sei ler #{path}"
    end
  end

  def self.declarations(path, source)
    scripts(path, source).flat_map do |code, offset|
      Scanner.new(code).declarations.map do |position, keyword|
        Declaration.new(line_of(source, offset + position), keyword)
      end
    rescue Illegible => error
      raise Illegible, "#{error.message}, no script da linha #{line_of(source, offset)}"
    end
  end

  def self.line_of(source, position)
    source[0...position].count("\n") + 1
  end

  def self.blank_erb(source)
    source.gsub(ERB) { |tag| (tag.start_with?("<%=") ? "_" : " ").ljust(tag.length) }
  end

  def self.blank_ruby(source)
    code = source.gsub(/^\s*#(?!\{).*$/) { |comment| " " * comment.length }
    # De dentro para fora, para a interpolação que tem chaves dentro.
    nil while code.gsub!(/#\{[^{}]*\}/) { |tag| "_".ljust(tag.length) } ||
              code.gsub!(/(#\{[^{}]*)\{([^{}]*)\}/) { "#{$1} #{$2} " }
    code
  end

  def self.script_blocks(code)
    code.to_enum(:scan, SCRIPT).filter_map do
      match = Regexp.last_match
      [match[2], match.begin(2)] if match[1].match?(RUNS_AS_SCRIPT) && match[2].present?
    end
  end

  def self.javascript_tags(source)
    source.to_enum(:scan, JAVASCRIPT_TAG).map do
      from = Regexp.last_match.end(0)
      [blank_erb(source[from...end_of_block(source, from)]), from]
    end
  end

  def self.end_of_block(source, from)
    depth = 1
    while (tag = source.match(ERB, from))
      depth += 1 if tag[0].match?(OPENS_BLOCK)
      depth -= 1 if tag[0].match?(CLOSES_BLOCK)
      return tag.begin(0) if depth.zero?
      from = tag.end(0)
    end
    source.length
  end

  class Scanner
    CLOSES = { "(" => ")", "[" => "]", "{" => "}", "${" => "}" }.freeze
    # Depois destes, a barra abre uma regex, e não uma divisão.
    BEFORE_REGEX = [nil, *"=(,:[!&|?{};+-*%<>~^".chars, *%w[return typeof case in of do else void delete]].freeze
    # Depois destes, `class` é valor, e não declaração.
    BEFORE_VALUE = ["=", "?", ":", ",", "&", "|", "!", ".", "new", "extends", "return", "typeof"].freeze

    def initialize(code)
      @scanner = StringScanner.new(code)
      @open = []
      @previous = nil
      @found = []
    end

    # As declarações soltas, como [posição, palavra].
    def declarations
      step until @scanner.eos?
      raise Illegible, "#{@open.last} sem par" if @open.any?
      @found
    end

    private
      def step
        if @scanner.skip(%r{\s+|//[^\n]*|/\*.*?\*/}m)
          nil
        elsif @scanner.skip(/"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'/m) || regex?
          @previous = "valor"
        elsif @scanner.skip(/`/)
          template
        elsif @scanner.check(/["']/)
          raise Illegible, "aspas sem par na posição #{@scanner.charpos}"
        elsif (word = @scanner.scan(/[\p{L}_$][\p{L}\p{N}_$]*/))
          record(word)
          @previous = word
        else
          bracket(@scanner.getch)
        end
      end

      def regex?
        BEFORE_REGEX.include?(@previous) &&
          @scanner.skip(%r{/(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n\[])+/[a-z]*})
      end

      # Até a crase que fecha, ou até o ${ }, cujo conteúdo volta a ser código.
      def template
        @scanner.skip(/(?:\\.|\$(?!\{)|[^`\\$])*/m)
        if @scanner.skip(/\$\{/)
          @open << "${"
          @previous = "{"
        elsif @scanner.skip(/`/)
          @previous = "valor"
        else
          raise Illegible, "crase sem par"
        end
      end

      def bracket(char)
        @previous = char
        if CLOSES.key?(char)
          @open << char
        elsif CLOSES.value?(char)
          opened = @open.pop
          raise Illegible, "#{char} sem par na posição #{@scanner.charpos}" unless CLOSES[opened] == char
          template if opened == "${"
        end
      end

      def record(word)
        return if @open.any? || @previous == "."
        declares = case word
                   when "let", "const" then @scanner.check(/\s*[\p{L}_$\[{]/)
                   when "class" then @scanner.check(/\s+[\p{L}_$]/) && BEFORE_VALUE.exclude?(@previous)
        end
        @found << [@scanner.charpos - word.length, word] if declares
      end
  end
end
