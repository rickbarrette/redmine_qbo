#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

class Estimate < QboBaseModel

  has_many :issues
  belongs_to :customer 
  validates_presence_of :doc_number, :id
  validates :id, uniqueness: true
  self.primary_key = :id
  qbo_sync push: false, label: :label_estimates, sync_path: :estimates_sync_path, position: 30

  include QboActivity
  qbo_activity 'qbo_estimates', icon: 'qbo-estimate', permissions: %i[view_customers write_estimates update_source_notes],
               title: ->(e) { I18n.t(:label_activity_estimate, number: e.doc_number, customer: e.activity_customer) },
               description: ->(e) { [e.activity_money(e[:total_amount]), e[:txn_status]].compact.join(' · ') },
               # The estimate editor for those who may open it (estimate_editor_link?), else its PDF
               url: ->(e) { RedmineQboBilling.estimate_editor_link? ? { controller: 'qbo_estimates', action: 'edit', id: e.id } : { controller: 'estimates', action: 'show', id: e.id } }

  def name
    to_s
  end

  # True once QuickBooks has turned it into an invoice (status cached by the sync). The estimate page also
  # checks for a linked invoice; either way a billed estimate can't be changed in Redmine.
  def billed?
    RedmineQboBilling::EstimateWriter::BILLED_STATUSES.include?(self[:txn_status].to_s)
  end

  # returns a human readable string
  def to_s
    return self[:doc_number]
  end

  # Also clears the estimate from its issues and drops the links from its lines to the issues made from them,
  # and its lines' sourcing notes and their history.
  # Invoice lines taken from it keep their source (it carries the estimate's number); refunds stay too.
  def self.remove_deleted_in_qbo(ids)
    ids = Array(ids)
    return if ids.empty?

    transaction do
      Issue.where(estimate_id: ids).update_all(estimate_id: nil)
      QboEstimateLineIssue.where(estimate_id: ids).delete_all
      QboEstimateLineNote.where(estimate_id: ids).delete_all
      QboEstimateJournal.where(estimate_id: ids).delete_all
      super
    end
  end

  # sync only one estimate by document number
  def self.sync_by_doc_number(number)
    QboSyncJob.perform_later(entity: model_name.name, doc_number: number)
  end
  
end