#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.


# The estimate line each invoice line was taken from. QuickBooks keeps only the invoice-level link to an
# estimate (it drops line-level ones), so the editor's E1234 badge is kept here; see QboInvoiceLineSource.
class CreateQboInvoiceLineSources < ActiveRecord::Migration[7.0]
  def up
    return if table_exists?(:qbo_invoice_line_sources)

    create_table :qbo_invoice_line_sources do |t|
      # QuickBooks ids: the invoice and its line, the estimate and its line
      t.string :invoice_id, null: false, limit: 30
      t.string :line_id, null: false, limit: 30
      t.string :estimate_id, null: false, limit: 30
      t.string :estimate_line_id, limit: 30
      t.string :estimate_number, limit: 30
      t.timestamps
    end
    add_index :qbo_invoice_line_sources, [:invoice_id, :line_id], unique: true, name: 'index_qbo_invoice_line_sources_on_line'
  end

  def down
    drop_table :qbo_invoice_line_sources if table_exists?(:qbo_invoice_line_sources)
  end
end
