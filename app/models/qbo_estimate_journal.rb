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
  # Missing until the sync brings in a new estimate
  belongs_to :estimate, optional: true

  serialize :details, type: Array, coder: JSON

  validates :estimate_id, presence: true

  # Changes a user makes in a row (ticking parts one by one) are shown as one entry
  GROUP_WITHIN = 5.minutes

  # On the activity page, with who did it. Not for View customers alone: they don't see sourcing notes.
  include QboActivity
  qbo_activity 'qbo_estimate_sourcing', icon: 'qbo-sourcing', permissions: %i[write_estimates update_source_notes],
               author: :user,
               title: ->(j) { j.activity_title },
               description: ->(j) { j.activity_description },
               url: ->(j) { { controller: 'qbo_estimates', action: 'edit', id: j.estimate_id, anchor: 'qbo-history' } }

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

  # Events for the activity page, newest first: each is the last journal of an entry as the history shows it, with the
  # changes of the whole entry
  def self.find_events(_event_type, user, from, to, options)
    return [] if options[:project] || options[:last_by_project] || !qbo_activity_visible_to?(user)

    scope = includes(:user, estimate: :customer).order(created_at: :desc, id: :desc)
    scope = scope.where(user_id: options[:author].id) if options[:author]
    scope = scope.where('qbo_estimate_journals.created_at >= ?', from) if from
    scope = scope.where('qbo_estimate_journals.created_at <= ?', to) if to
    # Several journals can make one event
    scope = scope.limit(options[:limit] * JOURNALS_PER_EVENT) if options[:limit]

    events = scope.to_a.reverse.group_by(&:estimate_id).values.flat_map do |journals|
      journals.chunk_while { |a, b| a.groups_with?(b) }.map do |group|
        group.last.tap { |journal| journal.entry_details = group.flat_map(&:details) }
      end
    end
    events = events.sort_by { |journal| [journal.created_at, journal.id] }.reverse
    options[:limit] ? events.first(options[:limit]) : events
  end

  JOURNALS_PER_EVENT = 10

  # The changes of the entry this journal ends (find_events), else its own
  attr_writer :entry_details

  def entry_details
    @entry_details || details
  end

  def activity_datetime
    created_at
  end

  def activity_title
    return I18n.t(:label_qbo_estimate_sourcing_plural) unless estimate

    I18n.t(:label_activity_estimate_sourcing, number: estimate.doc_number, customer: estimate.activity_customer)
  end

  # What was written, then each change on its own line, as plain text: the page escapes and shortens it
  def activity_description
    [notes.presence, *entry_details.map { |detail| self.class.detail_text(detail) }].compact.join("\n")
  end

  # The locale key of the sentence for a detail
  def self.detail_key(detail)
    case detail['property']
    when 'note'
      if detail['old'].nil? then :text_sourcing_note_set
      else detail['new'].nil? ? :text_sourcing_note_deleted : :text_sourcing_note_changed
      end
    when 'removed'
      detail['old'] || detail['status'] ? :text_sourcing_removed_was : :text_sourcing_removed
    else
      detail['new'] ? :"text_sourcing_#{detail['property']}" : :"text_sourcing_#{detail['property']}_cleared"
    end
  end

  # A detail as a plain sentence, e.g. "Lift Kit (line 2): marked Ordered". Not "#2" as in the history: the activity
  # feed would make that a link to issue #2.
  def self.detail_text(detail)
    line = detail['line'].presence || I18n.t(:label_sourcing_history_line)
    line = I18n.t(:text_sourcing_line_with_number, line: line, number: detail['number']) if detail['number']
    was = [(I18n.t(:"label_parts_#{detail['status']}") if detail['status']), detail['old']].compact.join(', ')
    I18n.t(detail_key(detail), line: line, old: detail['old'], new: detail['new'], was: was)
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
