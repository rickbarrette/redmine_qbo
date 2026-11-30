#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# A named estimate template for a common job: lines and notes saved from the estimate editor, inserted into
# estimates later (QboEstimatesController, qbo_estimates/_script). Built like QboDraft, without a customer.
#
# Prices follow the products/services list: a line saved at its product's price at the time is marked
# list_price and gets the product's current price whenever the template is used. A rate typed in on purpose (not
# the list price) stays as saved.
class QboEstimateTemplate < ApplicationRecord
  Line = RedmineQboBilling::EstimateForm::Line
  # What a template keeps of each line (no QuickBooks line or time activity ids)
  LINE_KEYS = %w[kind item_id item_name description quantity rate taxable].freeze

  belongs_to :user, optional: true

  validates :name, presence: true, length: { maximum: 100 }, uniqueness: { case_sensitive: false }
  normalizes :name, with: ->(name) { name.to_s.squish }

  scope :sorted, -> { order(:name) }

  # The editor's posted fields (estimate[...]): lines, customer memo and private note
  def fields=(params)
    params = params.to_h.stringify_keys
    rows = params['lines']
    rows = rows.values if rows.is_a?(Hash)
    lines = Array(rows).map { |row| Line.from_params(row) }.reject(&:blank?)
    prices = Item.where(id: lines.select(&:item?).map(&:item_id)).pluck(:id, :unit_price).to_h.transform_keys(&:to_s)

    self.data = {
      'customer_memo' => params['customer_memo'].to_s,
      'private_note' => params['private_note'].to_s,
      'lines' => lines.map do |line|
        stored = LINE_KEYS.index_with { |key| line.public_send(key) }
        stored['taxable'] = line.taxable?
        price = prices[line.item_id.to_s]
        # At the list price: follow the list (the rate saved is kept for a product that's gone)
        stored['list_price'] = true if line.item? && price && line.rate_value == BigDecimal(price.to_s)
        stored
      end
    }.to_json
  end

  def stored
    parsed = JSON.parse(data.presence || '{}')
    parsed.is_a?(Hash) ? parsed : {}
  rescue JSON::ParserError
    {}
  end

  def customer_memo
    stored['customer_memo'].to_s
  end

  def private_note
    stored['private_note'].to_s
  end

  # The lines as they'd go on an estimate today. A line whose product/service is gone or inactive keeps its
  # name, description and price but loses the product, so the editor flags it to be picked again.
  def lines
    rows = Array(stored['lines']).select { |row| row.is_a?(Hash) }
    items = Item.where(id: rows.map { |row| row['item_id'] }.compact).index_by { |item| item.id.to_s }

    rows.map do |row|
      line = Line.new(kind: row['kind'] == Line::SUBTOTAL ? Line::SUBTOTAL : nil, item_id: row['item_id'].presence,
                      item_name: row['item_name'].to_s, description: row['description'].to_s,
                      quantity: row['quantity'].to_s, rate: row['rate'].to_s, taxable: row['taxable'] == true)
      next line unless line.item_id

      item = items[line.item_id.to_s]
      if item&.active
        line.item_name = item.name
        line.rate = self.class.price(item.unit_price) if row['list_price'] || line.rate.blank?
      else
        line.item_id = nil
      end
      line
    end
  end

  # Names of the lines whose products/services are gone or inactive (to be picked again)
  def missing_items
    lines.select(&:unmatched_item?).map(&:item_name)
  end

  def line_count
    lines.count { |line| !line.subtotal? }
  end

  def subtotal
    lines.sum(BigDecimal('0'), &:amount)
  end

  # For the editor's insert: the lines priced today, and the notes
  def as_editor_json
    { id: id, name: name, customer_memo: customer_memo, private_note: private_note, missing_items: missing_items,
      lines: lines.map { |line| LINE_KEYS.index_with { |key| key == 'taxable' ? line.taxable? : line.public_send(key) } } }
  end

  # A price as the rate box shows it: 95, 12.5, 0.0375
  def self.price(value)
    return '' if value.nil?
    format('%.5f', BigDecimal(value.to_s)).sub(/\.?0+\z/, '')
  end
end
