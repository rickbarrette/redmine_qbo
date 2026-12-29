#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# An entry in an estimate's sourcing history, like an issue's journal: what a user wrote (notes), what they changed on
# its lines' sourcing notes and Ordered / Received (details), or both when saved together. Redmine only: nothing here is
# sent to QuickBooks, printed or emailed. Seen by those who may update sourcing notes
# (RedmineQboBilling.source_notes_editor?). Entries are only added, never changed.
class QboEstimateJournal < ActiveRecord::Base
  belongs_to :user, optional: true

  serialize :details, type: Array, coder: JSON

  validates :estimate_id, presence: true

  # Changes a user makes in a row (ticking parts one by one) are shown as one entry
  GROUP_WITHIN = 5.minutes

  # An entry as shown: one journal, or several in a row without notes
  Entry = Struct.new(:user, :created_at, :notes, :details, keyword_init: true)

  # Adds an entry, unless there's nothing to say. Returns it, or nil. details: see the detail methods below.
  def self.add(estimate_id, details: [], notes: nil, user: User.current)
    notes = notes.to_s.strip.presence
    return nil if details.empty? && notes.nil?

    create!(estimate_id: estimate_id.to_s, user: user, details: details, notes: notes)
  end

  # The estimate's Entries, oldest first
  def self.entries_for(estimate_id)
    return [] if estimate_id.blank?

    where(estimate_id: estimate_id.to_s).includes(:user).order(:created_at, :id).to_a
      .chunk_while { |a, b| a.groups_with?(b) }
      .map do |group|
        Entry.new(user: group.first.user, created_at: group.last.created_at, notes: group.first.notes,
                  details: group.flat_map(&:details))
      end
  end

  def groups_with?(following)
    notes.blank? && following.notes.blank? && user_id == following.user_id &&
      following.created_at - created_at <= GROUP_WITHIN
  end

  # What changed on a line, for details: its note, and Ordered / Received ticked or cleared. before and after are
  # QboEstimateLineNote#journal_state; a line without a record is an empty hash. Each names the line (record, its
  # QboEstimateLineNote) by its number and label at the time.
  def self.line_details(record, before, after)
    line = line_name(record)
    details = []
    if before['note'].presence != after['note'].presence
      details << line.merge('property' => 'note', 'old' => before['note'].presence, 'new' => after['note'].presence)
    end
    QboEstimateLineNote::STATUSES.each do |status|
      next if !!before[status] == !!after[status]

      details << line.merge('property' => status, 'new' => !!after[status])
    end
    details
  end

  # A line with a note or status was taken off the estimate, and they went with it
  def self.removed_detail(record, state)
    line_name(record).merge('property' => 'removed', 'old' => state['note'].presence,
                            'status' => QboEstimateLineNote::STATUSES.reverse.find { |status| state[status] }).compact
  end

  def self.line_name(record)
    { 'number' => record.number, 'line' => record.label }
  end
  private_class_method :line_name
end
