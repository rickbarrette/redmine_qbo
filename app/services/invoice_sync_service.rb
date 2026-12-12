#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

class InvoiceSyncService < SyncServiceBase
  
  private

  # Specify the local model this service syncs
  def self.model_class
    Invoice
  end

  # One deleted in QuickBooks while its webhook was missed would count in the business report forever
  def self.prune_on_full_sync?
    true
  end

  # Attach QBO Invoices to the local Issues
  def attach_documents(local, remote)
    InvoiceAttachmentService.new(local, remote).attach
  end

  # The customer's balance changes with every payment and invoice; QuickBooks' webhook names only the
  # payment or invoice, so the customer is read again here
  def after_sync_by_id(remote)
    sync_customer_of(remote)
  end

  map_attributes :balance, :doc_number, :due_date, :txn_date
  map_attribute :total_amount, :total
  # Man-hours: quantities of the labor products/services (plugin settings)
  map_attribute(:hours) { |remote| RedmineQboBilling::ManHours.hours(remote) }
  map_attribute :qbo_updated_at, "meta_data.last_updated_time"
  # Sales tax, and the day it was paid in full (nil while open), for reports such as monthly paid sales
  map_attribute(:tax_amount) { |remote| RedmineQboBilling::InvoicePaidOn.tax(remote) }
  map_attribute(:paid_on) { |remote| RedmineQboBilling::InvoicePaidOn.paid_on(remote) }
  map_belongs_to :customer

end