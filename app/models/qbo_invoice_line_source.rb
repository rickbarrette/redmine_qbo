#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.


# The estimate line an invoice line was taken from, for the invoice editor's E1234 badge. QuickBooks keeps only
# the invoice-level link to an estimate (it drops line-level ones), so the link is kept here, by QuickBooks
# invoice and line id. Written each time the editor saves the invoice (see InvoiceWriter.save).
class QboInvoiceLineSource < ApplicationRecord
  Line = RedmineQboBilling::EstimateForm::Line

  # Also the estimated hours a time line took the place of (estimated_quantity), with
  # the estimate the replaced line came from, if any
  validates :invoice_id, :line_id, presence: true

  # Replaces the invoice's sources with { line_id => Line } (lines with neither an estimate nor estimated hours
  # are left out)
  def self.record(invoice_id, lines_by_id)
    rows = lines_by_id.select { |id, line| id.present? && (line.from_estimate? || line.estimated_quantity_value) }.map do |id, line|
      { invoice_id: invoice_id.to_s, line_id: id.to_s, estimate_id: line.estimate_id.to_s.presence,
        estimate_line_id: line.estimate_line_id.to_s.presence, estimate_number: line.estimate_number.to_s.presence,
        estimated_quantity: line.estimated_quantity_value }
    end
    transaction do
      where(invoice_id: invoice_id.to_s).delete_all
      insert_all(rows.map { |row| row.merge(created_at: Time.current, updated_at: Time.current) }) if rows.any?
    end
  end

  # Gives the invoice's lines (EstimateForm::Line, with their QuickBooks ids) the estimate they were taken
  # from, and the estimated hours their time took the place of. Lines QuickBooks itself links to an estimate
  # keep that link.
  def self.apply(invoice_id, lines)
    sources = where(invoice_id: invoice_id.to_s).index_by(&:line_id)
    return lines if sources.empty?

    lines.each do |line|
      source = sources[line.id.to_s]
      next if source.nil? || line.subtotal?

      # [] is nil, not an error, on a database without the column yet
      line.estimated_quantity = RedmineQboBilling::EstimateWriter.plain_number(source[:estimated_quantity]).presence
      next if line.from_estimate? || source.estimate_id.blank?

      line.estimate_id = source.estimate_id
      line.estimate_line_id = source.estimate_line_id
      line.estimate_number = source.estimate_number
    end
  end
end
