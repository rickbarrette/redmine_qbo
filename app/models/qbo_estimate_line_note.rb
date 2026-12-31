#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
# A sourcing note on an estimate line (where the part comes from), kept in Redmine only: QuickBooks has no
# hidden lines, so nothing here is sent to it, printed or emailed. Written and read by users who may write
# estimates, in the estimate editor; shown on the work orders made from the estimate (issues/_show_details).
# Estimates only: notes aren't carried onto invoices or estimate templates.
class QboEstimateLineNote < ActiveRecord::Base
  belongs_to :updated_by, class_name: 'User', optional: true
  # Ordered and Received on a part line (ticked on the editor, the locked estimate's box or the parts sheet's
  # estimate page); a line can be ordered without a note
  belongs_to :ordered_by, class_name: 'User', optional: true
  belongs_to :received_by, class_name: 'User', optional: true

  validates :estimate_id, :line_id, presence: true
  validates :line_id, uniqueness: { scope: :estimate_id }

  scope :ordered, -> { order(:position, :id) }
  # Ordered but not received yet (the Parts on order page)
  scope :on_order, -> { where.not(ordered_at: nil).where(received_at: nil) }

  LABEL_LENGTH = 80

  STATUSES = %w[ordered received].freeze

  # The estimate's notes by QuickBooks line id: { "3" => "Vendor A, #12345, ETA Thu" }
  def self.for_estimate(estimate_id)
    return {} if estimate_id.blank?
    where(estimate_id: estimate_id.to_s).where.not(note: [nil, '']).pluck(:line_id, :note).to_h
  end

  # The estimate's records by QuickBooks line id, for the lines' Ordered and Received
  def self.statuses_for(estimate_id)
    return {} if estimate_id.blank?
    where(estimate_id: estimate_id.to_s).includes(:ordered_by, :received_by).index_by(&:line_id)
  end

  # The estimates with parts on order and those parts' records, in line order: [[estimate, [record, ...]], ...]. The
  # one waiting longest comes first. Whatever the estimate's status: a part can still be on its way once it's billed,
  # or need canceling once it's rejected.
  def self.on_order_by_estimate
    records = on_order.includes(:ordered_by).ordered.group_by(&:estimate_id)
    Estimate.where(id: records.keys).includes(:customer).map { |estimate| [estimate, records[estimate.id]] }
            .sort_by { |estimate, parts| [parts.map(&:ordered_at).min, estimate.id] }
  end

  # Ticks (value true) or clears Ordered or Received on one of the estimate's lines. Received implies ordered, and
  # clearing Ordered clears Received. remote (the QuickBooks estimate) is read only for a line without a record yet,
  # for its job, label and position; it can be a block, so it's only fetched when needed. Returns the record, or nil
  # when the line isn't on the estimate.
  def self.set_status(estimate_id, line_id, status, value, user: User.current, &remote)
    status = status.to_s
    raise ArgumentError, "unknown status #{status}" unless STATUSES.include?(status)

    record = find_by(estimate_id: estimate_id.to_s, line_id: line_id.to_s)
    unless record
      return nil unless value

      estimate = remote&.call
      lines = Array(estimate&.line_items)
      index = lines.index { |line| line.id.to_s == line_id.to_s }
      return nil unless index

      jobs = RedmineQboBilling::EstimateJobs.new(lines)
      record = new(estimate_id: estimate_id.to_s, line_id: line_id.to_s, position: positions(estimate)[line_id.to_s] || index, label: label_for(lines[index]),
                   job_line_id: jobs.job_line_id_for(RedmineQboBilling::EstimateJobs.line_key(lines[index], index)))
    end

    before = record.journal_state
    now = Time.current
    if value
      record.ordered_at ||= now
      record.ordered_by ||= user
      if status == 'received'
        record.received_at ||= now
        record.received_by ||= user
      end
    else
      record.assign_attributes(received_at: nil, received_by: nil)
      record.assign_attributes(ordered_at: nil, ordered_by: nil) if status == 'ordered'
    end

    transaction do
      if record.blank_record?
        record.destroy if record.persisted?
      else
        record.save!
      end
      details = QboEstimateJournal.line_details(record, before, record.journal_state)
      QboEstimateJournal.add(estimate_id, details: details, user: user)
    end
    record
  end

  def ordered?
    ordered_at.present?
  end

  def received?
    received_at.present?
  end

  # 'received', 'ordered' or nil: what the line's row is highlighted as
  def status
    if received? then 'received'
    elsif ordered? then 'ordered'
    end
  end

  # "Ordered by Jane Smith, 12/16/2026 10:15 AM" for a badge's tooltip; nil when not set. format turns the
  # time into text (the view's format_time).
  def status_title(status, format)
    at = public_send("#{status}_at")
    return nil unless at

    by = public_send("#{status}_by")
    I18n.t(:"text_part_#{status}_by", user: by&.name || I18n.t(:label_user_anonymous), time: format.call(at))
  end

  # The line's number in the editor, as of when the estimate was last saved in Redmine or the record was made
  def number
    position + 1
  end

  # What the estimate's history follows (QboEstimateJournal.line_details), as saved or about to be
  def journal_state
    { 'note' => note, 'ordered' => ordered?, 'received' => received? }
  end

  # Nothing left to keep: no note and neither box ticked
  def blank_record?
    note.blank? && !ordered? && !received?
  end

  # After the editor saved the estimate: the form's lines were sent in order (see EstimateWriter.build_lines),
  # so they line up with the saved estimate's lines once QuickBooks' own subtotal and the discount are left
  # out. That gives new lines their QuickBooks ids. If they don't line up, lines that already had an id keep
  # their note and new lines lose theirs (logged).
  # comment: what the user wrote for the estimate's history, see replace.
  def self.store(form, saved, comment: nil, user: User.current)
    sent = RedmineQboBilling::EstimateWriter.tidy_subtotals(form.filled_lines)
    remote = editable_lines(saved)
    notes =
      if sent.size == remote.size
        sent.zip(remote).to_h { |line, saved_line| [saved_line.id.to_s, line.source_note] }
      else
        Rails.logger.warn "[RedmineQboBilling] Estimate #{saved.id}: #{sent.size} lines sent, #{remote.size} saved; " \
                          'sourcing notes on new lines were not kept'
        ids = remote.map { |l| l.id.to_s }
        sent.select { |line| ids.include?(line.id.to_s) }.to_h { |line| [line.id.to_s, line.source_note] }
      end
    replace(saved, notes, comment: comment, user: user)
  end

  # Sets the estimate's notes to notes ({ line id => text }): blank notes and lines no longer on the estimate
  # lose theirs. A line that's ordered or received keeps its record (and its boxes) with no note. remote is the
  # QuickBooks estimate as saved, for each line's job, label and position. What changed goes in the estimate's history
  # (QboEstimateJournal), in one entry with comment, if any.
  def self.replace(remote, notes, comment: nil, user: User.current)
    lines = Array(remote.line_items)
    jobs = RedmineQboBilling::EstimateJobs.new(lines)
    positions = positions(remote)
    keep = []
    details = []

    transaction do
      lines.each_with_index do |line, index|
        line_id = line.id.to_s
        next if line_id.blank?

        text = notes[line_id].to_s.strip
        record = find_or_initialize_by(estimate_id: remote.id.to_s, line_id: line_id)
        next if text.empty? && !record.ordered? && !record.received?

        before = record.journal_state
        record.assign_attributes(note: text.presence, position: positions[line_id] || index,
                                 job_line_id: jobs.job_line_id_for(RedmineQboBilling::EstimateJobs.line_key(line, index)),
                                 label: label_for(line))
        record.updated_by = user if record.note_changed? || record.new_record?
        record.save!
        details.concat(QboEstimateJournal.line_details(record, before, record.journal_state))
        keep << line_id
      end

      on_estimate = lines.map { |line| line.id.to_s }
      where(estimate_id: remote.id.to_s).where.not(line_id: keep).ordered.each do |record|
        if on_estimate.include?(record.line_id)
          details.concat(QboEstimateJournal.line_details(record, record.journal_state, {}))
        else
          details << QboEstimateJournal.removed_detail(record, record.journal_state)
        end
        record.delete
      end
      QboEstimateJournal.add(remote.id, details: details, notes: comment, user: user)
    end
  end

  # Where the editor shows each of the estimate's lines, by line id, counting from 0: { "3" => 1 }
  def self.positions(remote)
    RedmineQboBilling::EstimateWriter.editor_lines(remote).each_with_index.to_h { |line, index| [line.id.to_s, index] }
  end

  # The estimate's lines as the editor shows them: all but QuickBooks' own subtotal and the discount
  def self.editable_lines(remote)
    Array(remote.line_items).reject { |l| l.detail_type.to_s == 'SubTotalLineDetail' || l.discount_item? }
  end

  # What the line was when the note was saved: its product/service and the start of its description
  def self.label_for(line)
    detail = line.respond_to?(:sales_line_item_detail) ? line.sales_line_item_detail : nil
    item = detail&.item_ref&.name.to_s.split(':').last.to_s.strip
    description = line.description.to_s.squish
    [item.presence, description.presence].compact.join(' — ').truncate(LABEL_LENGTH)
  end
end
