#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
# Sourcing notes on estimate lines (where a part comes from). Kept in Redmine only: QuickBooks has no hidden
# lines, so anything put on an estimate line prints and is emailed to the customer. job_line_id is the labor
# line the line belongs to (see RedmineQboBilling::EstimateJobs), so the work order made from that labor
# line shows its parts' notes; label and position are the line as it was when the note was saved.
class CreateQboEstimateLineNotes < ActiveRecord::Migration[7.0]
  def change
    return if table_exists?(:qbo_estimate_line_notes)

    create_table :qbo_estimate_line_notes do |t|
      t.bigint :estimate_id, null: false
      t.string :line_id, null: false
      t.string :job_line_id
      t.integer :position, null: false, default: 0
      t.string :label
      t.text :note, null: false
      t.references :updated_by, index: false
      t.timestamps
    end
    add_index :qbo_estimate_line_notes, [:estimate_id, :line_id], unique: true, name: 'index_qbo_estimate_line_notes_on_line'
  end
end
