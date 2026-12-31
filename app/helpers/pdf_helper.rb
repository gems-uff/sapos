# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "prawn/measurement_extensions"

module PdfHelper
  include ApplicationHelper

  HEIGHT = 90
  FOOTER_TOP_MARGIN = 2

  # A linha mais alta entre as fontes do documento, a da NotoSansMath, em
  # relação ao tamanho da letra.
  TALLEST_LINE = 1.5

  WATERMARK_ANGLE = 60
  WATERMARK_FONT_SIZE = 25
  # Folga entre a marca d'água e a borda do papel. Sem ela, o papel em que a
  # frase mal cabe — A4 em paisagem, medido — encosta a tinta na borda.
  WATERMARK_PAPER_MARGIN = 0.5.cm

  def header(pdf, title, pdf_config, options = {}, &block)
    if pdf_config.nil?
      # report, transcript, grades_report, schedule
      type = options[:pdf_type] || :report
      pdf_type = :"use_at_#{type}"
      pdf_config = (
        options[:pdf_config] ||
        ReportConfiguration.where(pdf_type => true).order(order: :desc).first ||
        ReportConfiguration.new
      )
    end

    pdf.bounding_box(
      [0, pdf.cursor],
      width: pdf.bounds.left + pdf.bounds.right,
      height: HEIGHT
    ) do
      pdf.bounding_box(
        [0, pdf.cursor],
        width: pdf.bounds.left + pdf.bounds.right - 170,
        height: 68
      ) do
        pdf.stroke_bounds
        pdf.pad(15) do
          pdf.text(
            "<b>#{typed_text(pdf_config.text)}</b>",
            align: :center, font_size: 9, inline_format: true
          )
        end
      end

      pdf.bounding_box(
        [0, pdf.cursor - 3],
        width: pdf.bounds.left + pdf.bounds.right - 170,
        height: 19
      ) do
        pdf.stroke_bounds

        pdf.fill_color "333399"
        pdf.fill_and_stroke_rectangle(
          [pdf.bounds.left, pdf.cursor],
          pdf.bounds.left + pdf.bounds.right,
          19
        )
        pdf.fill_color "ffffff"
        pdf.pad(5) do
          pdf.text(
            "<b>#{typed_text(title)}</b>",
            font_size: 11, align: :center,
            inline_format: true, character_spacing: 2.4
          )
        end
        pdf.fill_color "000080"
      end

      pdf.bounding_box(
        [pdf.bounds.left + pdf.bounds.right - 153, HEIGHT],
        width: 153, height: HEIGHT
      ) do
        unless options[:hide_logo_stroke_bounds]
          pdf.stroke_bounds
        end
        unless block.nil?
          yield
        else
          if pdf_config.image.present? && pdf_config.image_identifier.present?
            pdf.image(StringIO.new(pdf_config.image.read),
              at: [pdf_config.x, HEIGHT - pdf_config.y],
              vposition: :top,
              scale: pdf_config.scale)
          else
            pdf.image("#{Rails.root}/config/images/logoUFF.jpg",
              at: [13, 77],
              vposition: :top,
              scale: 0.4
            )
          end
        end
      end
    end
  end

  # O texto digitado numa caixa do navegador traz "\r\n", e o colado de um PDF ou
  # de um editor pode trazer tabulação e outros caracteres de controle, que
  # ninguém vê. As fontes não os têm, e eles sairiam como um quadrado; o "\r"
  # viria de uma fonte de reserva de linha mais alta, e o cabeçalho de quatro
  # linhas não caberia na caixa dele.
  def typed_text(text)
    text.to_s.tr("\t", " ").gsub(/[[:cntrl:]&&[^\n]]/, "")
  end

  def signature_footer(pdf, options = {})
    x = 5

    diff_width = options[:diff_width]
    diff_width ||= 0
    last_box_height = options[:qr_code_signature] ? 80 : 50
    last_box_width1 = 165
    last_box_width2 = 335

    last_box_y = pdf.bounds.bottom - FOOTER_TOP_MARGIN
    pdf.font("FreeMono", size: 8) do
      pdf.bounding_box(
        [0, last_box_y],
        width: last_box_width1, height: last_box_height
      ) do
        current_x = x
        if options[:qr_code_signature]
          qrcode_signature(pdf, { size: 80 })
        else
          pdf.stroke_bounds

          pdf.move_down last_box_height / 2
          pdf.draw_text(
            "#{I18n.t("pdf_content.enrollment.footer.location")}, #{I18n.localize(
              Date.current, format: :long
            )}", at: [current_x, pdf.cursor])
        end
      end
    end

    signature_font_size = options[:qr_code_signature] ? 8 : 6

    pdf.font("FreeMono", size: signature_font_size) do
      pdf.bounding_box(
        [last_box_width1, last_box_y],
        width: last_box_width2,
        height: last_box_height
      ) do
        pdf.stroke_bounds

        if options[:qr_code_signature]
          qrcode_url = download_by_identifier_reports_url(identifier: @qrcode_identifier)
          qrcode_signature_warning = I18n.t("pdf_content.enrollment.footer.qrcode_signature_warning")
          # Time.zone.now, nao Time.now: a linha AFIRMA "Horario de Brasilia", e
          # Time.now devolve a hora do sistema. Num servidor em UTC o documento
          # assinado sairia tres horas adiantado dizendo ser horario local. O
          # config.time_zone = "Brasilia" ja esta em config/application.rb; era
          # so nao ignora-lo.
          signed_at = "#{I18n.t("pdf_content.enrollment.footer.signed_by_qrcode")} #{I18n.l(Time.zone.now, format: :defaultdatetime)} (Horário de Brasília)"
          you_can_also_access = I18n.t("pdf_content.enrollment.footer.you_can_also_access")

          all_sentences = [qrcode_signature_warning, signed_at, you_can_also_access, qrcode_url]
          if options[:expires_at]
            valid_until = "#{I18n.t("pdf_content.enrollment.footer.valid_until")} #{I18n.l(Date.current + options[:expires_at].months, format: :default)}."
            all_sentences.append(valid_until)
          end

          center_around = all_sentences.max_by(&:size)
          pdf.move_down (last_box_height - signature_font_size * (all_sentences.count - 1)) / 2
          current_x = (last_box_width2 - pdf.width_of(center_around)) / 2

          pdf.draw_text(
            "#{qrcode_signature_warning}",
            at: [current_x, pdf.cursor]
          )

          pdf.move_down signature_font_size

          pdf.draw_text(
            signed_at,
            at: [current_x, pdf.cursor]
          )

          pdf.move_down signature_font_size

          pdf.draw_text(
            you_can_also_access,
            at: [current_x, pdf.cursor]
          )

          pdf.move_down signature_font_size

          pdf.draw_text(
            qrcode_url,
            at: [current_x, pdf.cursor]
          )
          if options[:expires_at]
            2.times { pdf.move_down signature_font_size }

            pdf.draw_text(
              valid_until,
              at: [current_x, pdf.cursor]
            )
          end
        else
          current_x = x
          pdf.move_down 8

          pdf.draw_text(
            "#{I18n.t("pdf_content.enrollment.footer.warning1")}",
            at: [current_x, pdf.cursor]
          )

          underline_width = 3.7
          pdf.move_down 30
          underline = "_" * 74
          current_x += (last_box_width2 - underline.size * underline_width) / 2

          pdf.draw_text(underline, at: [current_x, pdf.cursor])

          pdf.move_down 8
          font_width = 6.7
          coordinator_signature = I18n.t(
            "pdf_content.enrollment.footer.coordinator_signature"
          )
          current_x += (
            last_box_width2 - coordinator_signature.size * font_width
          ) / 2
          pdf.draw_text(coordinator_signature, at: [current_x, pdf.cursor])
        end
      end
    end

    pdf.font("FreeMono", size: 8) do
      pdf.bounding_box(
        [last_box_width1 + last_box_width2, last_box_y],
        width: pdf.bounds.right -
          last_box_width1 -
          last_box_width2 -
          diff_width,
        height: last_box_height
      ) do
        pdf.stroke_bounds
        current_x = x
        pdf.move_down last_box_height / 2
        pdf.draw_text(
          "#{I18n.t("pdf_content.enrollment.footer.page")} #{pdf.page_number}",
          at: [current_x, pdf.cursor]
        )
      end
    end
  end

  def datetime_footer(pdf, options = {})
    x = 5

    # diff_width = options[:diff_width]
    # diff_width ||= 0

    last_box_height = 30
    last_box_width1 = 165
    # last_box_width2 = 335

    last_box_y = pdf.bounds.bottom
    pdf.font("FreeMono", size: 8) do
      pdf.bounding_box(
        [0, last_box_y],
        width: last_box_width1,
        height: last_box_height
      ) do
        current_x = x
        pdf.move_down last_box_height / 2
        pdf.draw_text(
          "SAPOS - #{I18n.localize(Time.zone.now, format: :long)}",
          at: [current_x, pdf.cursor]
        )
      end
    end
  end

  # Alinha as colunas com espaços, na fonte de largura fixa. O escape do
  # inline_format alonga o texto e não o que se lê, então não entra na conta.
  def text_table(pdf, data_table, default_margin_indent)
    printed_size = ->(field) { field.to_s.gsub(/&(?:amp|lt|gt);/, " ").size }
    data_table = data_table.map { |row| Array(row).map { |field| field && typed_text(field) } }
    index = 0
    rows = data_table.collect { |row| "" }
    while true do
      column = data_table.collect { |row| row[index] }
      break if column.all? { |field| field.nil? }
      column_size = data_table.collect do |row|
        row[index + 1].nil? ? "" : row[index]
      end
      size = column_size.map(&printed_size).max
      column.each_with_index do |field, i|
        spaces = " " * [size - printed_size.call(field), 0].max
        rows[i] += field.to_s + spaces
      end
      index += 1
    end

    rows.each do |row|
      pdf.move_down default_margin_indent
      pdf.text(row, inline_format: true)
    end
  end


  def new_document(name, title, options = {}, &block)
    type = options[:pdf_type] || :report
    pdf_config = setup_pdf_config(type, options)

    document = prawn_document({
      page_size: "A4",
      left_margin: 0.6.cm,
      right_margin: (
        0.6.cm + ((options[:page_layout] == :landscape) ? 1.87 : 1.25)
      ),
      top_margin: 0.8.cm,
      bottom_margin: (
        !pdf_config.no_signature? ? 96 + FOOTER_TOP_MARGIN : 1.cm
      ),
      filename: name
    }.merge(options)) do |pdf|
      freefont_directory = "#{Rails.root}/vendor/assets/fonts/gnu-freefont/"
      dejavu_font_directory = "#{Rails.root}/vendor/assets/fonts/dejavu-fonts/"
      noto_font_directory = "#{Rails.root}/vendor/assets/fonts/noto-fonts/"

      pdf.font_families.update("FreeMono" => {
        normal: freefont_directory + "FreeMono.ttf",
        bold: freefont_directory + "FreeMonoBold.ttf",
        italic: freefont_directory + "FreeMonoOblique.ttf",
        bold_italic: freefont_directory + "FreeMonoBoldOblique.ttf"
      })

      pdf.font_families.update("FreeSans" => {
        normal: freefont_directory + "FreeSans.ttf",
        bold: freefont_directory + "FreeSansBold.ttf",
        italic: freefont_directory + "FreeSansOblique.ttf",
        bold_italic: freefont_directory + "FreeSansBoldOblique.ttf"
      })

      pdf.font_families.update("FreeSerif" => {
        normal: freefont_directory + "FreeSerif.ttf",
        bold: freefont_directory + "FreeSerifBold.ttf",
        italic: freefont_directory + "FreeSerifItalic.ttf",
        bold_italic: freefont_directory + "FreeSerifBoldItalic.ttf"
      })

      pdf.font_families.update("DejaVuSans" => {
        normal: dejavu_font_directory + "DejaVuSans.ttf",
        bold: dejavu_font_directory + "DejaVuSans-Bold.ttf",
        italic: dejavu_font_directory + "DejaVuSans-Oblique.ttf",
        bold_italic: dejavu_font_directory + "DejaVuSans-BoldOblique.ttf"
      })

      pdf.font_families.update("DejaVuSerif" => {
        normal: dejavu_font_directory + "DejaVuSerif.ttf",
        bold: dejavu_font_directory + "DejaVuSerif-Bold.ttf",
        italic: dejavu_font_directory + "DejaVuSerif-Italic.ttf",
        bold_italic: dejavu_font_directory + "DejaVuSerif-BoldItalic.ttf"
      })

      pdf.font_families.update("DejaVuSansMono" => {
        normal: dejavu_font_directory + "DejaVuSansMono.ttf",
        bold: dejavu_font_directory + "DejaVuSansMono-Bold.ttf",
        italic: dejavu_font_directory + "DejaVuSansMono-Oblique.ttf",
        bold_italic: dejavu_font_directory + "DejaVuSansMono-BoldOblique.ttf"
      })

      pdf.font_families.update("NotoSansMath" => {
        normal: noto_font_directory + "NotoSansMath-Regular.ttf",
        bold: noto_font_directory + "NotoSansMath-Regular.ttf",
        italic: noto_font_directory + "NotoSansMath-Regular.ttf",
        bold_italic: noto_font_directory + "NotoSansMath-Regular.ttf"
      })

      # Helvetica, Times-Roman e Courier não vão dentro do arquivo, e o caractere
      # que elas não têm impede o documento de sair. O texto sem fonte escolhida
      # sai na FreeSans, e o modelo de declaração que pede uma das três com
      # <font name="..."> recebe a família equivalente. O nome que já diz o estilo
      # (Times-Bold) recebe o arquivo daquele estilo.
      { "Helvetica" => "FreeSans", "Times-Roman" => "FreeSerif", "Courier" => "FreeMono" }.each do |standard, embedded|
        files = pdf.font_families[embedded]
        pdf.font_families[standard].each do |style, name|
          pdf.font_families.update(name => files.transform_values { files[style] })
        end
        pdf.font_families.update(standard => files)
      end
      pdf.font "FreeSans"

      # adicionar fonts com mais caracteres diferentes como Noto ou DejaVu
      fallback_families = ["NotoSansMath", "FreeSans", "FreeMono", "FreeSerif", "DejaVuSans", "DejaVuSerif", "DejaVuSansMono"]

      # O Prawn procura o caractere só no estilo do texto, e há caractere que a
      # família só tem em pé (✅ na FreeSerif): em itálico ou negrito ele não
      # era achado e o documento não saía. Cada família entra de novo, depois de
      # todas, com o arquivo em pé nos quatro estilos.
      upright_families = fallback_families.map do |family|
        upright = pdf.font_families[family][:normal]
        "#{family}Upright".tap do |name|
          pdf.font_families.update(name => { normal: upright, bold: upright, italic: upright, bold_italic: upright })
        end
      end
      pdf.fallback_fonts(fallback_families + upright_families)

      pdf.fill_color "000080"
      pdf.stroke_color "000080"
      header(pdf, title, pdf_config)
      yield pdf

      if pdf_config.qr_code?
        pdf.repeat(:all, dynamic: true) do
          signature_footer(pdf, { qr_code_signature: true, expires_at: pdf_config.expiration_in_months })
        end
      elsif pdf_config.manual?
        pdf.repeat(:all, dynamic: true) do
          signature_footer(pdf)
        end
      else
        pdf.repeat(:all, dynamic: true) do
          datetime_footer(pdf)
        end
      end
      if options[:watermark] && pdf_config.signature_type != "qr_code"
        pdf.create_stamp("watermark") do
          # canvas dá as coordenadas da PÁGINA. A marca não pode se apoiar na
          # caixa de texto: as margens do documento são assimétricas e a de
          # baixo ainda cresce para caber o rodapé de assinatura, então apoiada
          # nela a marca subiria junto com o rodapé.
          pdf.canvas do
            pdf.fill_color "993333"
            pdf.font("FreeMono", size: WATERMARK_FONT_SIZE) do
              band = watermark_band(
                pdf.bounds.width, pdf.bounds.height, pdf.font.height
              )
              pdf.rotate(WATERMARK_ANGLE, origin: band[:center]) do
                pdf.text_box(
                  I18n.t("pdf_content.watermark"),
                  at: [band[:left], band[:top]],
                  width: band[:width],
                  height: band[:height],
                  align: :center,
                  valign: :center,
                  single_line: true,
                  overflow: :shrink_to_fit
                )
              end
            end
            pdf.fill_color "000000"
          end
        end
        pdf.repeat(:all) { pdf.stamp("watermark") }
      end
    end

    if pdf_config.qr_code_signature && !pdf_config.preview
      uploader = PdfUploader.new
      uploader.store!({ base64_contents: Base64.encode64(document), filename: name })

      if options[:report].present?
        @report.identifier = @qrcode_identifier
        @report.carrierwave_file = uploader.file&.file
      else
        Report.create!(
          expires_at: pdf_config.expiration_in_months.present? ? Date.current + pdf_config.expiration_in_months.months : nil,
          user: current_user,
          carrierwave_file: uploader.file&.file,
          file_name: name,
          identifier: @qrcode_identifier
        )
      end
    end

    document
  end

  def pdf_list_with_title(pdf, title, data, options = {}, &block)
    width = (pdf.bounds.left + pdf.bounds.right).floor
    width = options[:width] if options.has_key? :width

    pdf_table_with_title(pdf, [width], title, [], data, options) do |table|
      table.column(0).align = :left
      table.column(0).font = "FreeMono"
      # table.column(0).size = 10
      table.column(0).padding = [2, 5]
      yield table unless block.nil?
    end
  end

  def pdf_table_with_title(
    pdf, widths, title, header, data, options = {}, &block
  )
    title_distance = 3
    title_distance = options[:title_distance] if options.has_key?(
      :title_distance
    )
    options[:distance] = 0 unless options.has_key? :distance

    # Table
    pdf.move_down title_distance
    pdf.table(title, column_widths: [widths.sum],
              width: widths.sum,
              row_colors: ["E5E5FF"],
              cell_style: { font: "FreeSans",
                            size: 9,
                            inline_format: true,
                            border_width: 1,
                            border_color: "000080",
                            align: :left,
                            padding: [2, 4]
              }
    )
    simple_pdf_table(pdf, widths, header, data, options, &block)
  end

  def simple_pdf_table(pdf, widths, header, data, options = {}, join_header_and_table = false, &block)
    if not join_header_and_table
      # Header
      unless header.empty?
        pdf.table(header, column_widths: widths,
                  width: widths.sum,
                  row_colors: ["E5E5FF"],
                  cell_style: { font: "FreeSans",
                                size: 9,
                                inline_format: true,
                                border_width: 1,
                                borders: [:top, :left, :right, :bottom],
                                border_color: "000080",
                                align: :center,
                                padding: [2, 2]
                }
        )
      end

      # Content
      unless data.empty?
        pdf.fill_color "000000"
        pdf.table(data, column_widths: widths,
                  width: widths.sum,
                  row_colors: ["F2F2FF", "E5E5FF"],
                  cell_style: { font: "FreeSans",
                                size: 9,
                                inline_format: true,
                                border_width: 1,
                                borders: [:left, :right],
                                border_color: "000080",
                                align: :center,
                                padding: 2
                  }
        ) do |table|
          table.row(0).borders = [:top, :left, :right]
          yield table unless block.nil?
        end
        pdf.fill_color "000080"
        pdf.stroke do
          pdf.horizontal_line 0, (pdf.bounds.left + pdf.bounds.right).floor
        end
      end

    else
      # Header and Content
      unless data.empty?
        pdf.table(header + data, column_widths: widths, header: true,
                  width: widths.sum,
                  row_colors: ["F2F2FF", "E5E5FF"],
                  cell_style: { font: "FreeSans",
                                size: 9,
                                inline_format: true,
                                border_width: 1,
                                borders: [:left, :right],
                                border_color: "000080",
                                align: :center,
                                padding: 2
                  }
        ) do |table|
          table.before_rendering_page do |page|
            page.row(0).background_color = "E5E5FF"
            page.row(0).borders = [:top, :bottom, :left, :right]
            page.row(0).column(0).align = :center
            page.row(0).column(-1).align = :center

            if page.row_count > 1
              page.rows(1 .. -1).text_color = "000000"
              page.row(-1).borders = [:bottom, :left, :right]
            end
          end

          yield table unless block.nil?
        end
        pdf.fill_color "000080"
        pdf.stroke do
          pdf.horizontal_line 0, (pdf.bounds.left + pdf.bounds.right).floor
        end
      end
    end
  end
  def qrcode_signature(pdf, options = {})
    @qrcode_identifier ||= generate_qr_code_key
    while Report.where(identifier: @qrcode_identifier).exists?
      @qrcode_identifier = generate_qr_code_key
    end

    data = download_by_identifier_reports_url(identifier: @qrcode_identifier)

    pdf.print_qr_code(data, extent: options[:size] || 80, align: :center)
  end

  # Faixa em que a marca d'água é escrita: atravessa o centro da página no
  # ângulo do carimbo, com o maior comprimento que o papel permite nesse ângulo.
  # Centrar o texto na faixa e girar a faixa em torno do centro da página
  # centra a marca no papel — qualquer que seja o comprimento da frase, que
  # muda quando alguém edita ou traduz `pdf_content.watermark`, e qualquer que
  # seja o tamanho do papel.
  #
  # A faixa é mais comprida que a página, e por isso começa fora dela (`left`
  # negativo em A4): quem a limita é a diagonal, depois do giro.
  def watermark_band(page_width, page_height, band_height,
                     angle = WATERMARK_ANGLE)
    radians = angle * Math::PI / 180
    available_width = page_width - (2 * WATERMARK_PAPER_MARGIN)
    available_height = page_height - (2 * WATERMARK_PAPER_MARGIN)
    # Divisão por zero devolve Infinity, então o ângulo reto (sem componente
    # horizontal) e o ângulo nulo caem no lado que de fato limita a faixa.
    width = [
      available_width / Math.cos(radians).abs,
      available_height / Math.sin(radians).abs
    ].min
    {
      width: width,
      height: band_height,
      left: (page_width - width) / 2.0,
      top: (page_height + band_height) / 2.0,
      center: [page_width / 2.0, page_height / 2.0]
    }
  end

  def setup_pdf_config(pdf_type, options)
    pdf_type_property = :"use_at_#{pdf_type}"
    config = options[:pdf_config] ||
        ReportConfiguration.where(pdf_type_property => true).order(order: :desc).first ||
        ReportConfiguration.new
    if options[:override].present?
      config.assign_attributes(options[:override])
    end

    config
  end

  # A chave abre o documento assinado pelo endereco que o QR code leva
  # (download_by_identifier): e credencial, e cada caractere sai do gerador
  # criptografico. O sample sem `random:` usa o gerador comum do Ruby, cuja
  # sequencia se reconstroi a partir de saidas observadas.
  def generate_qr_code_key
    alphabet = "2346789BCDFGHJKMPQRTVWXY".chars
    10.times.map { alphabet.sample(random: SecureRandom) }
      .insert(5, "-").join("")
  end

  def parse_align_segments(text, default = :justify)
    segments = []
    return [{ align: default, text: "" }] if text.nil?
    regex = /<div\s+style=["']text-align:\s*(left|center|right|justify);\s*["']>(?:\r?\n)?(.*?)(?:\r?\n)?<\/div>(?:\r?\n)?/m
    # regex = /\{% comment\s*align:(left|center|right|justify)\s*%\}(?:\r?\n)?(.*?)(?:\r?\n)?\{% endcomment %\}(?:\r?\n)?/m
    pos = 0
    while (m = regex.match(text, pos))
      before = text[pos...m.begin(0)]
      segments << { align: default, text: before } unless before.nil? || before.empty?
      segments << { align: m[1].to_sym, text: m[2] || "" }
      pos = m.end(0)
    end
    tail = text[pos..-1]
    segments << { align: default, text: tail } unless tail.nil? || tail.empty?
    segments
  end

  def print_multipage_text_with_alignments(pdf, text, box_width, box_height, align = :justify, used_box_height = 0)
    pdf.move_down 30
    pdf.font("FreeSerif", size: 12) do
      pdf.fill_color "000000"
      segments = parse_align_segments(typed_text(text), align)
      segments.each do |seg|
        # the text is printed as markup: the template wrote it and the data
        # that filled it was escaped by the formatter that rendered it
        seg_text = seg[:text]
        left = (pdf.bounds.width - box_width) / 2
        # what does not fit comes back as the formatted text that was not
        # printed, and is printed on the next page as it is: measuring it to
        # cut the text by its length loses the characters of the markup
        not_printed = pdf.text_box seg_text,
          at: [left, pdf.cursor],
          width: box_width,
          height: box_height - used_box_height,
          align: seg[:align],
          inline_format: true
        next_box = pdf.height_of(seg_text, width: box_width, align: seg[:align], inline_format: true, final_gap: true)
        used_box_height += next_box
        pdf.move_down next_box
        while not_printed.size > 0
          # a letter taller than the page would go to the next page forever
          printing = not_printed.map do |fragment|
            next fragment if fragment[:size].nil?
            fragment.merge(size: [fragment[:size], box_height / TALLEST_LINE].min)
          end
          pdf.start_new_page
          not_printed = pdf.formatted_text_box printing,
            at: [left, pdf.cursor],
            width: box_width,
            height: box_height,
            align: seg[:align]
          used_box_height = pdf.height_of_formatted(printing, width: box_width, align: seg[:align], final_gap: true)
        end
      end
    end
  end
end

Prawn::Document.extensions << PdfHelper
