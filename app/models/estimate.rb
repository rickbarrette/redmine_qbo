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
  qbo_activity 'qbo_estimates', icon: 'qbo-estimate', permissions: %i[view_customers write_estimates],
               title: ->(e) { I18n.t(:label_activity_estimate, number: e.doc_number, customer: e.activity_customer) },
               description: ->(e) { [e.activity_money(e[:total_amount]), e[:txn_status]].compact.join(' · ') },
               url: ->(e) { { controller: 'estimates', action: 'show', id: e.id } }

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

  # sync only one estimate by document number
  def self.sync_by_doc_number(number)
    QboSyncJob.perform_later(entity: model_name.name, doc_number: number)
  end
  
end