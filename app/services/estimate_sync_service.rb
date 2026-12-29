#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

class EstimateSyncService < SyncServiceBase

  # sync only one estimate
  def sync_by_doc_number(number)
    log "Syncing estimate by doc number #{number}"
    QboConnectionService.with_qbo_service(entity: @entity) do |service|
      persist(service.find_by( :doc_number, number).first)
    end
  end
  
  private

  # Specify the local model this service syncs
  def self.model_class
    Estimate
  end

  # One deleted in QuickBooks while its webhook was missed would count in the business report forever
  def self.prune_on_full_sync?
    true
  end

  map_attributes :doc_number, :txn_date
  map_attribute :total_amount, :total
  map_attribute :txn_status
  # Man-hours: quantities of the labor products/services (plugin settings)
  map_attribute(:hours) { |remote| RedmineQboBilling::ManHours.hours(remote) }
  # Sales tax, so the business report can compare estimates and invoices without it
  map_attribute(:tax_amount) { |remote| RedmineQboBilling::InvoicePaidOn.tax(remote) }
  map_belongs_to :customer

  # Also who wrote it, for the estimates to follow up (RedmineQboBilling::EstimateFollowUps). Kept as it was when
  # QuickBooks' settings, which say what field that is, can't be read.
  def process_attributes(local, remote)
    super
    return unless company_settings?

    name = RedmineQboBilling::EstimateWriter.custom_value(remote, @sales_person_field, RedmineQboBilling::Company::SALES_PERSON_NAME)
    name = name.strip.presence
    local.sales_person = name if local[:sales_person] != name
  end

  # Looked up once per sync, also when it fails: Company.settings asks QuickBooks again each time it has nothing
  # cached, and asking for every estimate gets the sync throttled (429)
  def company_settings?
    return @company_settings if defined?(@company_settings)

    @company_settings = RedmineQboBilling::Company.settings.present?
    @sales_person_field = RedmineQboBilling::Company.sales_person_field if @company_settings
    log 'QuickBooks settings unavailable: sales people are left as they were' unless @company_settings
    @company_settings
  end

end