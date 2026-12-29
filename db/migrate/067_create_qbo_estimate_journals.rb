#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# An estimate's sourcing history (QboEstimateJournal): entries people wrote, and what changed on its lines'
# sourcing notes and Ordered / Received. Redmine only, like the notes. details is JSON; label in it is the line as
# it was then, since the line may be gone later.
class CreateQboEstimateJournals < ActiveRecord::Migration[7.0]
  def change
    return if table_exists?(:qbo_estimate_journals)

    create_table :qbo_estimate_journals do |t|
      t.bigint :estimate_id, null: false
      t.references :user, index: false
      t.text :notes
      # Room for the old and new text of every line's note
      t.text :details, limit: 16.megabytes - 1
      t.datetime :created_at, null: false
    end
    add_index :qbo_estimate_journals, [:estimate_id, :created_at], name: 'index_qbo_estimate_journals_on_estimate'
  end
end
