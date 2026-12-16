#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
# Ordered and Received on an estimate's part lines, kept with the line's sourcing note (Redmine only). A line can
# be ordered without a note, so the note may now be empty. Who ticked each and when are kept for the badges.
class AddPartStatusToQboEstimateLineNotes < ActiveRecord::Migration[7.0]
  def change
    change_column_null :qbo_estimate_line_notes, :note, true
    add_column :qbo_estimate_line_notes, :ordered_at, :datetime
    add_reference :qbo_estimate_line_notes, :ordered_by, index: false
    add_column :qbo_estimate_line_notes, :received_at, :datetime
    add_reference :qbo_estimate_line_notes, :received_by, index: false
  end
end
