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

  validates :estimate_id, :line_id, :note, presence: true
  validates :line_id, uniqueness: { scope: :estimate_id }

  scope :ordered, -> { order(:position, :id) }

  LABEL_LENGTH = 80

  # The estimate's notes by QuickBooks line id: { "3" => "Vendor A, #12345, ETA Thu" }
  def self.for_estimate(estimate_id)
    return {} if estimate_id.blank?
    where(estimate_id: estimate_id.to_s).pluck(:line_id, :note).to_h
  end

  # The notes a work order shows: an issue made from a labor line gets that line's job (the labor line and its
  # parts and notes); another issue on the estimate (e.g. the parent work order) gets all of them
  def self.for_issue(issue)
    link = QboEstimateLineIssue.find_by(issue_id: issue.id)
    if link
      where(estimate_id: link.estimate_id).where('job_line_id = :id OR line_id = :id', id: link.line_id.to_s).ordered
    elsif issue.estimate_id.present?
      where(estimate_id: issue.estimate_id).ordered
    else
      none
    end
  end

  # After the editor saved the estimate: the form's lines were sent in order (see EstimateWriter.build_lines),
  # so they line up with the saved estimate's lines once QuickBooks' own subtotal and the discount are left
  # out. That gives new lines their QuickBooks ids. If they don't line up, lines that already had an id keep
  # their note and new lines lose theirs (logged).
  def self.store(form, saved, user: User.current)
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
    replace(saved, notes, user: user)
  end

  # Sets the estimate's notes to notes ({ line id => text }): blank notes and lines no longer on the estimate
  # lose theirs. remote is the QuickBooks estimate as saved, for each line's job, label and position.
  def self.replace(remote, notes, user: User.current)
    lines = Array(remote.line_items)
    jobs = RedmineQboBilling::EstimateJobs.new(lines)
    keep = []

    transaction do
      lines.each_with_index do |line, index|
        line_id = line.id.to_s
        text = notes[line_id].to_s.strip
        next if line_id.blank? || text.empty?

        record = find_or_initialize_by(estimate_id: remote.id.to_s, line_id: line_id)
        record.assign_attributes(note: text, position: index,
                                 job_line_id: jobs.job_line_id_for(RedmineQboBilling::EstimateJobs.line_key(line, index)),
                                 label: label_for(line))
        record.updated_by = user if record.note_changed? || record.new_record?
        record.save!
        keep << line_id
      end
      where(estimate_id: remote.id.to_s).where.not(line_id: keep).delete_all
    end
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
