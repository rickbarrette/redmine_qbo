#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.


class AddCustomerContactDetails < ActiveRecord::Migration[7.0]
  COLUMNS = { email: :string, billing_address: :text, shipping_address: :text, notes: :text }.freeze

  def up
    # The customer's contact details, kept by the customer sync so pages, reminders and search don't ask
    # QuickBooks. nil until the customer next syncs (a full customer sync fills in every customer).
    COLUMNS.each do |name, type|
      add_column :customers, name, type, null: true unless column_exists?(:customers, name)
    end
  end

  def down
    COLUMNS.each_key { |name| remove_column :customers, name if column_exists?(:customers, name) }
  end
end
