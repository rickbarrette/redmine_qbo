#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

class CustomerSyncService < SyncServiceBase

  private

  # Specify the local model this service syncs
  def self.model_class
    Customer
  end

  # Determine if the local entity should be deleted (e.g. if it's marked inactive in QBO)
  def destroy_local?(remote)
    !remote.active?
  end

  map_attribute :name, :display_name
  map_phone :phone_number, :primary_phone
  map_phone :mobile_phone_number, :mobile_phone
  # A changed balance saves the customer, which also starts a new cache for its QuickBooks details
  map_attribute(:balance) { |remote| remote.balance.nil? ? nil : BigDecimal(remote.balance.to_s).round(2) }
  # QuickBooks' Taxable flag: false for a tax-exempt customer, nil when QuickBooks doesn't say
  # Contact details, so pages, reminders and search don't ask QuickBooks ("" when QuickBooks has none)
  map_attribute(:email) { |remote| remote.email_address&.address.to_s }
  map_attribute(:billing_address) { |remote| RedmineQboBilling::EstimateWriter.format_address(remote.billing_address) }
  map_attribute(:shipping_address) { |remote| RedmineQboBilling::EstimateWriter.format_address(remote.shipping_address) }
  map_attribute(:notes) { |remote| remote.notes.to_s }
  map_attribute(:taxable) { |remote| remote.taxable.nil? ? nil : remote.taxable.to_s == 'true' }

end