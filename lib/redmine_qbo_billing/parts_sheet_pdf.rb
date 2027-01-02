#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
require 'rqrcode'

module RedmineQboBilling
  # A printable parts order sheet for one estimate: its parts (lines with a product that isn't labor or a
  # service, see EstimateForm::Line#part?) in estimate order, each with its quantity, its sourcing note (QboEstimateLineNote) or a line to
  # write one in, and Ordered and Received boxes: ticked, with the date, once marked on the estimate
  # (QboEstimateLineNote), else empty to tick on paper. The QR code opens the estimate. Plugins print stamps in the
  # header (e.g. redmine_qbo_calendar: SCHEDULED and the next appointment), see .hook_stamps. Internal: no prices,
  # and only for users who may write estimates.
  #
  #   PartsSheetPdf.of_estimate(id, url: edit_qbo_estimate_url(id)).render
  class PartsSheetPdf
    MARGIN = 12.0      # mm
    QR_SIZE = 26.0
    ROW_MIN = 11.0     # mm: room to write a source by hand
    LINE = 4.6         # mm per line of text
    DETAIL_LINE = 3.8  # mm per line of a part's description
    PAD = 1.5
    BOX = 4.5          # a checkbox
    # Column widths in mm; the source takes the rest
    COLUMNS = { ordered: 17.0, received: 17.0, qty: 12.0, part: 72.0 }.freeze

    # ordered_at / received_at: when the part was marked on the estimate, else nil
    Part = Struct.new(:quantity, :name, :description, :sku, :note, :ordered_at, :received_at, keyword_init: true)

    # The estimate's parts, in order
    def self.parts(form)
      lines = form.lines.select(&:part?)
      skus = Item.where(id: lines.map(&:item_id)).pluck(:id, :sku).to_h.transform_keys(&:to_s)
      statuses = form.part_statuses
      lines.map do |line|
        status = statuses[line.id.to_s] if line.id.present?
        Part.new(quantity: line.quantity.presence || '1', name: line.item_name.to_s.split(':').last.to_s.strip,
                 description: line.description.to_s.strip, sku: skus[line.item_id.to_s].presence,
                 note: line.source_note.to_s.strip.presence, ordered_at: status&.ordered_at, received_at: status&.received_at)
      end
    end

    # What other plugins stamp on the sheet's header (:qbo_parts_sheet_stamps): each listener returns a string or
    # a list of them, e.g. "SCHEDULED Thu Dec 18, 8:00 AM"
    def self.hook_stamps(form)
      Redmine::Hook.call_hook(:qbo_parts_sheet_stamps, { estimate_id: form.id, customer_id: form.customer_id })
                   .flatten.compact.map { |stamp| stamp.to_s.squish }.reject(&:empty?)
    end

    # An estimate's sheet, with the work orders this user can see (read from QuickBooks: see QboErrorHandling)
    def self.of_estimate(id, url:, user: User.current)
      form = EstimateWriter.load(id)
      work_orders = EstimateWriter.linked_issues(form.id).visible(user).order(:id).to_a
      new(form, url: url, work_orders: work_orders, stamps: hook_stamps(form), user: user)
    end

    def initialize(form, url:, work_orders: [], stamps: [], user: User.current)
      @form = form
      @url = url
      @work_orders = work_orders
      @stamps = Array(stamps)
      @user = user
      @parts = self.class.parts(form)
    end

    def render
      @pdf = Redmine::Export::PDF::ITCPDF.new(::I18n.locale.to_s)
      @pdf.set_title(title)
      @pdf.set_print_footer(false)
      @pdf.set_margins(MARGIN, MARGIN, MARGIN)
      @pdf.set_auto_page_break(false)
      # No padding inside cells, so a block of n lines is exactly n line heights and the rows can be measured
      @pdf.set_cell_padding(0)
      @pdf.add_page('P', 'LETTER')
      header
      table_header
      if @parts.empty?
        @pdf.SetFontStyle('I', 11)
        @pdf.set_xy(MARGIN, @y + 4)
        @pdf.RDMCell(width, 6, I18n.t(:text_parts_sheet_no_parts), 0, 1, 'L')
      else
        @parts.each { |part| row(part) }
      end
      @pdf.output
    end

    def filename
      "parts #{@form.doc_number.presence || @form.id}.pdf"
    end

    private

    def title
      I18n.t(:label_parts_sheet_title, number: @form.doc_number)
    end

    def width
      @pdf.get_page_width - (2 * MARGIN)
    end

    def source_width
      width - COLUMNS.values.sum
    end

    def page_bottom
      @pdf.get_page_height - MARGIN
    end

    # Title, customer, date and work orders on the left; the QR code (opens the estimate) on the right
    def header
      left = width - QR_SIZE - 4
      @pdf.SetFontStyle('B', 20)
      @pdf.set_xy(MARGIN, MARGIN)
      @pdf.RDMCell(left, 9, title, 0, 1, 'L')

      if @form.customer_name.present?
        @pdf.SetFontStyle('B', 14)
        text(left, "#{I18n.t(:field_customer)}: #{@form.customer_name}", height: 7)
      end
      @pdf.SetFontStyle('', 11)
      text(left, I18n.t(:text_parts_sheet_printed, date: format_date(@user.today), user: @user.name), gray: true)
      if @work_orders.any?
        orders = @work_orders.map { |issue| "##{issue.id} #{issue.subject}" }.join(', ')
        text(left, "#{I18n.t(:label_parts_sheet_work_orders)}: #{orders}", gray: true)
      end
      ordered = @parts.count(&:ordered_at)
      if ordered.positive?
        text(left, I18n.t(:text_parts_sheet_status, received: @parts.count(&:received_at), count: @parts.size, ordered: ordered),
             gray: true)
      end
      stamps(left)
      # Where the left column ends (the QR code's caption moves the cursor back up)
      bottom = @pdf.get_y

      draw_qr(@url, MARGIN + width - QR_SIZE, MARGIN, QR_SIZE)
      @pdf.SetFontStyle('', 7)
      @pdf.set_xy(MARGIN + width - QR_SIZE, MARGIN + QR_SIZE)
      @pdf.RDMCell(QR_SIZE, 3, I18n.t(:text_parts_sheet_scan), 0, 0, 'C')

      @y = [bottom, MARGIN + QR_SIZE + 3].max + 4
    end

    def text(w, value, gray: false, height: 5.6)
      @pdf.set_text_color(90, 90, 90) if gray
      @pdf.set_x(MARGIN)
      @pdf.RDMMultiCell(w, height, value, 0, 'L', 0, 1)
      @pdf.set_text_color(0, 0, 0)
    end

    def table_header
      @pdf.SetFontStyle('B', 9)
      @pdf.set_fill_color(235, 236, 238)
      @pdf.set_draw_color(160, 160, 160)
      @pdf.set_line_width(0.2)
      x = MARGIN
      [[:ordered, :label_parts_ordered, 'C'], [:received, :label_parts_received, 'C'], [:qty, :label_parts_sheet_qty, 'C'],
       [:part, :label_parts_sheet_part, 'L']].each do |key, label, align|
        @pdf.set_xy(x, @y)
        @pdf.RDMCell(COLUMNS[key], 7, " #{I18n.t(label)} ", 1, 0, align, 1)
        x += COLUMNS[key]
      end
      @pdf.set_xy(x, @y)
      @pdf.RDMCell(source_width, 7, " #{I18n.t(:label_source_note)}", 1, 0, 'L', 1)
      @y += 7
    end

    def lines_in(text, w)
      text.present? ? @pdf.get_num_lines(text, w) : 0
    end

    def row(part)
      part_w = COLUMNS[:part] - (2 * PAD)
      @pdf.SetFontStyle('B', 10)
      name_lines = lines_in(part.name, part_w)
      @pdf.SetFontStyle('', 8.5)
      detail = [part.description.presence, (I18n.t(:text_parts_sheet_sku, sku: part.sku) if part.sku)].compact.join("\n")
      detail_lines = lines_in(detail, part_w)
      @pdf.SetFontStyle('', 10)
      note_lines = lines_in(part.note, source_width - (2 * PAD))

      height = [(name_lines * LINE) + (detail_lines.positive? ? 0.8 + (detail_lines * DETAIL_LINE) : 0), note_lines * LINE,
                ROW_MIN].max + (2 * PAD)
      if @y + height > page_bottom
        @pdf.add_page('P', 'LETTER')
        # Which estimate a loose page belongs to
        @pdf.SetFontStyle('', 9)
        @pdf.set_text_color(90, 90, 90)
        @pdf.set_xy(MARGIN, MARGIN)
        @pdf.RDMCell(width, 5, [title, @form.customer_name.presence].compact.join(' · '), 0, 1, 'L')
        @pdf.set_text_color(0, 0, 0)
        @y = MARGIN + 7
        table_header
      end

      x = MARGIN
      # Cell borders
      @pdf.set_draw_color(160, 160, 160)
      (COLUMNS.values + [source_width]).each do |w|
        @pdf.rect(x, @y, w, height, 'D')
        x += w
      end

      # Ordered and received boxes, level with the first line: ticked, with the date, when marked on the estimate
      x = MARGIN
      [:ordered, :received].each do |key|
        box_x = x + ((COLUMNS[key] - BOX) / 2)
        @pdf.set_draw_color(0, 0, 0)
        @pdf.set_line_width(0.35)
        @pdf.rect(box_x, @y + PAD, BOX, BOX, 'D')
        @pdf.set_line_width(0.2)
        if (at = part.public_send("#{key}_at"))
          tick(box_x, @y + PAD)
          @pdf.SetFontStyle('', 7)
          @pdf.set_xy(x, @y + PAD + BOX + 0.6)
          @pdf.RDMCell(COLUMNS[key], 3, short_date(at), 0, 0, 'C')
        end
        x += COLUMNS[key]
      end

      @pdf.SetFontStyle('B', 11)
      @pdf.set_xy(x, @y + PAD)
      @pdf.RDMCell(COLUMNS[:qty], LINE, part.quantity, 0, 0, 'C')
      x += COLUMNS[:qty]

      @pdf.SetFontStyle('B', 10)
      @pdf.set_xy(x + PAD, @y + PAD)
      @pdf.RDMMultiCell(part_w, LINE, part.name, 0, 'L', 0, 1)
      if detail.present?
        @pdf.SetFontStyle('', 8.5)
        @pdf.set_text_color(80, 80, 80)
        @pdf.set_xy(x + PAD, @y + PAD + (name_lines * LINE) + 0.8)
        @pdf.RDMMultiCell(part_w, DETAIL_LINE, detail, 0, 'L', 0, 1)
        @pdf.set_text_color(0, 0, 0)
      end
      x += COLUMNS[:part]

      if part.note
        @pdf.SetFontStyle('', 10)
        @pdf.set_xy(x + PAD, @y + PAD)
        @pdf.RDMMultiCell(source_width - (2 * PAD), LINE, part.note, 0, 'L', 0, 1)
      else
        # No source yet: a line to write one in
        @pdf.set_draw_color(120, 120, 120)
        @pdf.line(x + 3, @y + height - 3.5, x + source_width - 3, @y + height - 3.5)
      end

      @y += height
    end

    def format_date(date)
      ::I18n.l(date)
    end

    # When a part was marked, short (12/16), in the user's time zone
    def short_date(time)
      zone = @user.respond_to?(:time_zone) && @user.time_zone
      (zone ? time.in_time_zone(zone) : time.localtime).strftime('%-m/%-d')
    end

    # Plugins' stamps (see .hook_stamps): bold, in a heavy box, one after another
    def stamps(w)
      return if @stamps.empty?

      @pdf.SetFontStyle('B', 13)
      x = MARGIN
      y = @pdf.get_y + 1.5
      @stamps.each do |stamp|
        stamp_w = [@pdf.get_string_width(stamp) + 6, w].min
        if x > MARGIN && x + stamp_w > MARGIN + w
          x = MARGIN
          y += 10
        end
        @pdf.set_line_width(0.7)
        @pdf.set_draw_color(0, 0, 0)
        @pdf.rect(x, y, stamp_w, 8, 'D')
        @pdf.set_xy(x, y)
        @pdf.RDMCell(stamp_w, 8, stamp, 0, 0, 'C')
        x += stamp_w + 3
      end
      @pdf.set_line_width(0.2)
      @pdf.set_xy(MARGIN, y + 8)
    end

    # A tick in a checkbox at (x, y)
    def tick(x, y)
      @pdf.set_line_width(0.6)
      @pdf.line(x + 0.9, y + 2.4, x + 1.9, y + 3.6)
      @pdf.line(x + 1.9, y + 3.6, x + 3.8, y + 0.9)
      @pdf.set_line_width(0.2)
    end

    # The code's dark modules as black boxes, a row's neighbours joined into one box (as redmine_qbo_purchase_requests'
    # signs draw them, so it prints sharp)
    def draw_qr(text, x, y, size)
      modules = RQRCode::QRCode.new(text, level: :m).modules
      count = modules.size
      cell = size / count
      bleed = cell * 0.12
      @pdf.set_fill_color(0, 0, 0)
      modules.each_with_index do |row, r|
        c = 0
        while c < count
          if row[c]
            start = c
            c += 1 while c < count && row[c]
            @pdf.rect(x + (start * cell), y + (r * cell), ((c - start) * cell) + bleed, cell + bleed, 'F')
          else
            c += 1
          end
        end
      end
    end
  end
end
