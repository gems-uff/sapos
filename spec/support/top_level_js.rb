# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "prism"
require "strscan"

# Acha `let`, `const` e `class` no nível superior dos scripts que as views e o
# código Ruby escrevem. O que ele não consegue ler sai como Illegible, com o
# motivo e a linha, em vez de passar por limpo.
#
# O JavaScript não passa por um parser: o Scanner acompanha chaves, parênteses e
# colchetes por fora de string, template literal, regex e comentário, que é o que
# decide se a declaração está solta. O Ruby (do .rb e das tags do ERB) passa pelo
# Prism, que diz onde o script começa e acaba e quais trechos são alternativos.
#
# Fora do alcance, sem aviso: o que só existe ao rodar (o valor de <%= %> e de
# #{}, que viram um nome, _), o atributo onclick, o script montado sem citar
# <script>, javascript_tag, content_tag, tag.script nem render js:, e a barra
# depois de objeto literal ({} / 2), lida como começo de regex.
module TopLevelJs
  class Illegible < StandardError
    attr_reader :line

    def initialize(message, line)
      super(message)
      @line = line
    end
  end

  Declaration = Struct.new(:line, :keyword)

  # Um script achado: de onde veio (:js_erb, :tag ou :ruby), as versões do código
  # a ler (uma por ramo de <% if %>/<% else %>) e a linha de cada posição.
  Script = Struct.new(:origin, :versions, :line_at)

  ERB = /<%(?!%).*?%>/m
  # O comentário entra para que o <script> dentro dele não conte.
  SCRIPT = %r{<!--.*?-->|<script\b(?<attributes>[^>]*)>(?:(?<code>.*?)</script[\s/>]|(?<open>))}mi
  TYPE = /(?:\A|\s)type\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/i
  # O tipo vazio roda; o de outro nome (modelo, JSON) não; o module tem escopo próprio.
  RUNS_AS_SCRIPT = %r{\A\s*(?:(?:text|application)/(?:x-)?(?:java|ecma|j|live)script[\d.]*\s*(?:;.*)?)?\s*\z}i

  def self.scripts(path, source)
    case path
    when /\.erb\z/ then ErbSource.new(source).scripts(whole: path.end_with?(".js.erb"))
    when /\.rb\z/ then RubySource.new(source).scripts
    else raise ArgumentError, "não sei ler #{path}"
    end
  end

  def self.declarations(path, source)
    scripts(path, source).flat_map { |script| declarations_in(script) }
  end

  def self.declarations_in(script)
    found = script.versions.flat_map { |code| Scanner.new(code).declarations }
    found.uniq.sort_by(&:first).map { |position, keyword| Declaration.new(script.line_at.(position), keyword) }
  rescue Scanner::Unreadable => error
    raise Illegible.new(error.message, script.line_at.(error.position))
  end

  def self.line_of(source, position)
    source[0...position].count("\n") + 1
  end

  # Os <script> de um texto, como [código, posição no texto].
  def self.script_tags(text, line_at)
    text.to_enum(:scan, SCRIPT).filter_map do
      match = Regexp.last_match
      next if match[:attributes].nil?
      line = line_at.(match.begin(0))
      next unless runs?(match[:attributes].match(TYPE)&.captures&.compact&.first, line)
      raise Illegible.new("<script> sem </script> no mesmo texto", line) if match[:open]
      [match[:code], match.begin(:code)] if match[:code].present?
    end
  end

  def self.runs?(type, line)
    raise Illegible.new("o tipo do <script> só se sabe ao rodar", line) if type&.include?("_")
    type.nil? || type.match?(RUNS_AS_SCRIPT)
  end

  # O Ruby de um arquivo e os scripts que ele escreve em string.
  class RubySource
    # Texto de uma string, em pedaços [texto, começo, fim], os dois últimos no arquivo.
    Literal = Struct.new(:pieces) do
      def text = pieces.map(&:first).join
    end
    WRAPPERS = %i[html_safe strip squish freeze].freeze

    def initialize(source, ruby = source)
      @source = source
      result = Prism.parse(ruby, partial_script: true)
      if result.failure?
        error = result.errors.first
        raise Illegible.new("Ruby que não se lê: #{error.message}", line_of(error.location.start_character_offset))
      end
      @tree = result.value
    end

    def scripts
      nodes.flat_map { |node| written_by_call(node) || written_in_string(node) }
    end

    private
      def line_of(position) = TopLevelJs.line_of(@source, position)

      # Todos os nós, menos os pedaços de uma string, que se lê inteira.
      def nodes(node = @tree)
        children = string?(node) ? embedded(node) : node.compact_child_nodes
        [node, *children.flat_map { |child| nodes(child) }]
      end

      # Uma string, ou uma soma em que um dos lados é string.
      def string?(node)
        case node
        when Prism::StringNode, Prism::InterpolatedStringNode then true
        when Prism::CallNode then sides(node).any? { |side| string?(side) }
        else false
        end
      end

      def sides(call)
        operands = [call.receiver, *call.arguments&.arguments]
        call.name == :+ && operands.compact.size == 2 ? operands : []
      end

      # O código Ruby que está dentro da string.
      def embedded(node)
        parts = case node
                when Prism::StringNode then []
                when Prism::InterpolatedStringNode then node.parts
                else sides(node)
        end
        parts.flat_map { |part| string?(part) ? embedded(part) : [part] }
      end

      # nil se o nó não for texto escrito ali.
      def literal(node)
        pieces = pieces_of(node)
        Literal.new(pieces) if pieces
      end

      def pieces_of(node)
        if node.is_a?(Prism::StringNode)
          [[node.unescaped, node.content_loc.start_character_offset, node.content_loc.end_character_offset]]
        elsif string?(node)
          parts = node.is_a?(Prism::InterpolatedStringNode) ? node.parts : sides(node)
          parts.flat_map { |part| pieces_of(part) || [["_", part.location.start_character_offset, part.location.end_character_offset]] }
        elsif node.is_a?(Prism::CallNode) && WRAPPERS.include?(node.name) && node.receiver
          pieces_of(node.receiver)
        elsif node.is_a?(Prism::CallNode) && node.name == :raw && node.arguments
          pieces_of(node.arguments.arguments.first)
        end
      end

      # A linha do arquivo para uma posição do texto. A quebra escrita (\n) não
      # anda no arquivo; a do heredoc anda.
      def line_at(literal)
        lambda do |position|
          piece = literal.pieces.find do |text, _, _|
            next true if position < text.length
            position -= text.length
            false
          end
          text, from, to = piece || literal.pieces.last
          [line_of(from) + text[0...position].count("\n"), line_of([to - 1, from].max)].min
        end
      end

      def written_in_string(node)
        text = literal(node) if string?(node)
        return [] unless text&.text&.match?(/<script\b/i)

        TopLevelJs.script_tags(text.text, line_at(text)).map { |code, from| script_of(code, from, text) }
      end

      def script_of(code, from, literal)
        Script.new(:ruby, [code], ->(position) { line_at(literal).(from + position) })
      end

      # O script que a chamada recebe: javascript_tag, content_tag(:script),
      # tag.script e render js:. nil se a chamada não for nenhuma delas.
      def written_by_call(node)
        return unless node.is_a?(Prism::CallNode)

        arguments = node.arguments&.arguments.to_a
        options = arguments.reverse.find { |argument| argument.is_a?(Prism::KeywordHashNode) || argument.is_a?(Prism::HashNode) }
        contents = arguments - [options]
        case node.name
        when :render
          code = option(options, "js")
          return code && [script_in(code, "render js:")]
        when :javascript_tag then nil
        when :content_tag then return unless name_of(contents.shift) == "script"
        when :script then return unless node.receiver&.slice == "tag"
        else return
        end

        return [] unless runs?(option(options, "type"), node)
        [contents.any? ? script_in(contents.first, node.name) : script_in_block(node)]
      end

      def runs?(type, node)
        line = line_of(node.location.start_character_offset)
        raise Illegible.new("o tipo do #{node.name} só se sabe ao rodar", line) if type && name_of(type).nil?
        TopLevelJs.runs?(type && name_of(type), line)
      end

      def option(options, name)
        options&.elements.to_a.grep(Prism::AssocNode).find { |pair| name_of(pair.key) == name }&.value
      end

      def name_of(node)
        node.unescaped if node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)
      end

      def script_in(node, call)
        text = literal(node)
        return script_of(text.text, 0, text) if text

        raise Illegible.new("o script de #{call} não está escrito ali", line_of(node.location.start_character_offset))
      end

      def script_in_block(node)
        body = node.block.body if node.block.is_a?(Prism::BlockNode)
        script_in(body.is_a?(Prism::StatementsNode) ? body.body.last : node, node.name)
      end
  end

  # Um .erb: o HTML (ou o JavaScript, no .js.erb) e o Ruby das tags. O Ruby é o
  # arquivo com o que está fora das tags em branco, na mesma posição.
  class ErbSource < RubySource
    def initialize(source)
      @tags = source.to_enum(:scan, ERB).map { Regexp.last_match.begin(0)...Regexp.last_match.end(0) }
      @text = source.gsub(ERB) { |tag| (tag.start_with?("<%=") ? "_" : " ").ljust(tag.length) }
      ruby = source.gsub(/[^\n]/, " ")
      @tags.each { |tag| ruby[tag] = ruby_of(source[tag]) }
      super(source, ruby)
    end

    def scripts(whole:)
      written = whole ? [[@text, 0]] : TopLevelJs.script_tags(@text, method(:line_of))
      written.map { |code, from| script_between(whole ? :js_erb : :tag, from, from + code.length) } + super()
    end

    private
      # A tag sem os delimitadores. A quebra de linha no lugar do fechamento
      # separa os comandos e encerra o comentário.
      def ruby_of(tag)
        return " " * tag.length if tag.start_with?("<%#")

        opening = tag[/\A<%[-=]*/]
        closing = tag[/-?%>\z/]
        "#{" " * opening.length}#{tag[opening.length...-closing.length]}#{"\n".ljust(closing.length)}"
      end

      def script_between(origin, from, to)
        versions = alternatives(from...to).map do |out|
          code = @text.dup
          out.each { |range| code[range] = " " * range.size }
          code[from...to]
        end
        Script.new(origin, versions, ->(position) { line_of(from + position) })
      end

      # O bloco que começa numa tag e acaba noutra é texto do arquivo.
      def script_in_block(node)
        return super unless node.block.is_a?(Prism::BlockNode)

        from = tag_at(node.block.opening_loc)
        to = tag_at(node.block.closing_loc)
        from == to ? super : script_between(:tag, from.end, to.begin)
      end

      def tag_at(location)
        @tags.find { |tag| tag.cover?(location.start_character_offset) }
      end

      # O que tirar do texto para ler um ramo de cada condicional por vez, em
      # listas de trechos. Todo ramo fica em ao menos uma versão, e os de mesma
      # ordem saem juntos: o primeiro com o primeiro, o segundo com o segundo.
      def alternatives(range)
        inside = conditionals.select { |branches| within?(branches, range) }
        outer = inside.reject { |one| inside.any? { |other| other.any? { |branch| within?(one, branch) } } }
        options = outer.map do |branches|
          branches.flat_map { |branch| alternatives(branch).map { |out| out + (branches - [branch]) } }
        end
        Array.new(options.map(&:size).max || 1) { |i| options.flat_map { |option| option[i] || option.last } }
      end

      def within?(branches, range)
        range.begin <= branches.first.begin && branches.last.end <= range.end
      end

      # Os ramos, como trechos do texto, de cada if, unless e case com mais de um.
      def conditionals
        @conditionals ||= nodes.filter_map do |node|
          tags = marks_of(node).to_a.map { |mark| tag_at(mark) }
          next if tags.size < 3 || tags.uniq.size < tags.size
          tags.each_cons(2).map { |opening, closing| opening.end...closing.begin }
        end
      end

      # As palavras que separam os ramos, da que abre o primeiro ao end.
      def marks_of(node)
        case node
        when Prism::IfNode
          return unless node.if_keyword_loc&.slice == "if" && node.end_keyword_loc
          [node.if_keyword_loc, *marks_after(node.subsequent), node.end_keyword_loc]
        when Prism::UnlessNode
          [node.keyword_loc, *marks_after(node.else_clause), node.end_keyword_loc] if node.end_keyword_loc
        when Prism::CaseNode
          [*node.conditions.map(&:keyword_loc), *marks_after(node.else_clause), node.end_keyword_loc]
        when Prism::CaseMatchNode
          [*node.conditions.map(&:in_loc), *marks_after(node.else_clause), node.end_keyword_loc]
        end
      end

      def marks_after(branch)
        case branch
        when Prism::ElseNode then [branch.else_keyword_loc]
        when Prism::IfNode then [branch.if_keyword_loc, *marks_after(branch.subsequent)]
        else []
        end
      end
  end

  class Scanner
    class Unreadable < StandardError
      attr_reader :position

      def initialize(message, position)
        super(message)
        @position = position
      end
    end

    Opened = Struct.new(:char, :position, :before)

    CLOSES = { "(" => ")", "[" => "]", "{" => "}", "${" => "}" }.freeze
    GAP = %r{(?>\s+)|//[^\n]*|/\*.*?\*/}m
    # O que segue a palavra quando ela declara: o nome, ou o que ela desmonta.
    NAME = /(?:#{GAP})*[\p{L}_$\[{]/
    CLASS_NAME = /(?:#{GAP})+[\p{L}_$]/
    # Depois destes, a barra abre uma regex, e não uma divisão. O "if()" é o
    # parêntese que fecha a condição de um if, while, for ou with.
    BEFORE_REGEX = [nil, "if()", "=>", *"=(,:[!&|?{};+-*%<>~^".chars,
      *%w[return typeof case in of do else void delete throw new instanceof await yield]].freeze
    CONDITIONED = %w[if while for with].freeze
    # Depois destes, `class` é valor, e não declaração.
    BEFORE_VALUE = ["=>", "=", "?", ":", ",", "&", "|", "!", ".", "new", "extends", "return", "typeof"].freeze

    def initialize(code)
      @scanner = StringScanner.new(code)
      @open = []
      @previous = nil
      @found = []
    end

    # As declarações soltas, como [posição, palavra].
    def declarations
      step until @scanner.eos?
      raise Unreadable.new("#{@open.last.char} sem par", @open.last.position) if @open.any?
      @found
    end

    private
      def step
        if @scanner.skip(GAP)
          nil
        elsif @scanner.skip(/"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'/m) || regex?
          @previous = "valor"
        elsif @scanner.skip(/`/)
          template
        elsif @scanner.check(/["']/)
          raise Unreadable.new("aspas sem par", @scanner.charpos)
        elsif (word = @scanner.scan(/[\p{L}_$][\p{L}\p{N}_$]*/))
          record(word)
          @previous = @previous == "." ? "valor" : word
        elsif @scanner.skip(/\+\+|--/)
          # Depois de um valor (i++) o que segue ainda é valor; antes dele (++i), não.
          @previous = BEFORE_REGEX.include?(@previous) ? "+" : "valor"
        elsif @scanner.skip(/=>/)
          @previous = "=>"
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
        start = @scanner.charpos - 1
        @scanner.skip(/(?:\\.|\$(?!\{)|[^`\\$])*/m)
        if @scanner.skip(/\$\{/)
          @open << Opened.new("${", @scanner.charpos - 2)
          @previous = "{"
        elsif @scanner.skip(/`/)
          @previous = "valor"
        else
          raise Unreadable.new("crase sem par", start)
        end
      end

      def bracket(char)
        before = @previous
        @previous = char
        if CLOSES.key?(char)
          @open << Opened.new(char, @scanner.charpos - 1, before)
        elsif CLOSES.value?(char)
          opened = @open.pop
          raise Unreadable.new("#{char} sem par", @scanner.charpos - 1) unless opened && CLOSES[opened.char] == char
          @previous = "if()" if char == ")" && CONDITIONED.include?(opened.before)
          template if opened.char == "${"
        end
      end

      def record(word)
        return if @open.any? || @previous == "."
        declares = case word
                   when "let", "const" then @scanner.check(NAME)
                   when "class" then @scanner.check(CLASS_NAME) && BEFORE_VALUE.exclude?(@previous)
        end
        @found << [@scanner.charpos - word.length, word] if declares
      end
  end
end
