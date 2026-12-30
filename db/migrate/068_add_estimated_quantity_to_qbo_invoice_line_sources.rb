#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.


# The estimated hours an invoice line's imported time took the place of ("Replace this line" in the import), kept
# with the line's other Redmine-only details; see QboInvoiceLineSource. A time line has no estimate line of its
# own, so the estimate is optional now.
class AddEstimatedQuantityToQboInvoiceLineSources < ActiveRecord::Migration[7.0]
  def up
    change_column_null :qbo_invoice_line_sources, :estimate_id, true
    add_column :qbo_invoice_line_sources, :estimated_quantity, :decimal, precision: 12, scale: 4
  end

  def down
    execute 'DELETE FROM qbo_invoice_line_sources WHERE estimate_id IS NULL'
    remove_column :qbo_invoice_line_sources, :estimated_quantity
    change_column_null :qbo_invoice_line_sources, :estimate_id, false
  end
end
