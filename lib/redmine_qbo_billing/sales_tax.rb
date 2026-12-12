#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

module RedmineQboBilling
  # The sales tax rate the estimate/invoice editor uses to estimate the tax before QuickBooks works out the
  # real figure on save. A saved document's own rate comes from its saved tax (worked out in the editor); this
  # gives the rate for everything else:
  #   * the plugin setting "Sales tax rate", when filled in (an override), otherwise
  #   * the rate QuickBooks charged on the most recent taxed invoice or estimate, learned and cached.
  # Rates are percents (7 for 7%).
  module SalesTax
    CACHE_KEY = 'redmine_qbo_billing:learned_tax_rate'
    CACHE_TIME = 12.hours
    # Nothing learned (no taxed invoice yet, or QuickBooks couldn't be read): look again sooner
    MISSING_CACHE_TIME = 10.minutes
    # How many recent taxed invoices and estimates to try before giving up
    RECENT_DOCUMENTS = 5

    module_function

    # The rate for a document that hasn't been taxed by QuickBooks yet, or nil when there's none to go by
    def default_rate
      override_rate || learned_rate
    end

    # The plugin setting, or nil when it's blank (or not a positive number)
    def override_rate
      value = (Setting.plugin_redmine_qbo || {})['sales_tax_rate'].to_s.strip.delete('%')
      return nil if value.empty?

      rate = BigDecimal(value)
      rate.positive? ? rate : nil
    rescue ArgumentError, TypeError
      nil
    end

    # The rate on the most recent taxed invoice or estimate, cached
    def learned_rate
      cached = Rails.cache.read(CACHE_KEY)
      return (cached == :none ? nil : cached) unless cached.nil?

      rate = learn_rate
      Rails.cache.write(CACHE_KEY, rate || :none, expires_in: rate ? CACHE_TIME : MISSING_CACHE_TIME)
      rate
    end

    def forget!
      Rails.cache.delete(CACHE_KEY)
    end

    # Reads the latest taxed invoices and estimates from QuickBooks (local records only cache the tax, not
    # the rate), newest first: by date, then by when they were last saved
    def learn_rate
      latest = latest_taxed(Invoice) + latest_taxed(Estimate)
      latest = latest.sort_by { |doc| [doc.txn_date || Date.new(0), doc.updated_at || Time.at(0)] }.reverse
      latest.first(RECENT_DOCUMENTS).each do |doc|
        rate = rate_of(fetch(doc))
        return rate if rate
      rescue StandardError => e
        Rails.logger.warn "[RedmineQboBilling] Could not read #{doc.class.name.downcase} #{doc.id}'s sales tax: #{e.message}"
      end
      nil
    end

    def latest_taxed(model)
      model.where('tax_amount > 0').order(txn_date: :desc, updated_at: :desc).limit(RECENT_DOCUMENTS)
           .select(:id, :txn_date, :updated_at).to_a
    end

    def fetch(doc)
      service = doc.is_a?(Estimate) ? QboEstimateService : QboInvoiceService
      service.with_service { |s| s.fetch_by_id(doc.id) }
    end

    # A QuickBooks document's sales tax rate: its tax lines' percents added up (e.g. a state and a city
    # rate), or its tax over the amount QuickBooks taxed. nil when it wasn't taxed.
    def rate_of(remote)
      detail = remote.respond_to?(:txn_tax_detail) ? remote.txn_tax_detail : nil
      lines = Array(detail&.lines).map(&:tax_line_detail).compact
      return nil if lines.empty?

      percent = lines.sum(BigDecimal('0')) { |l| BigDecimal(l.tax_percent.to_s.presence || '0') }
      return percent.round(4) if percent.positive?

      tax = BigDecimal(detail.total_tax.to_s.presence || '0')
      taxed = BigDecimal(lines.first.net_amount_taxable.to_s.presence || '0')
      tax.positive? && taxed.positive? ? (tax * 100 / taxed).round(4) : nil
    end

    # Whether QuickBooks charges the customer sales tax: false only when the customer is marked not
    # taxable (tax exempt). Read from the synced flag; a customer not synced since it was added is looked up
    # in QuickBooks. True when unknown, e.g. QuickBooks couldn't be read.
    def customer_taxable?(customer)
      return true unless customer
      return customer[:taxable] unless customer[:taxable].nil?

      customer.details&.taxable.to_s != 'false'
    rescue StandardError => e
      Rails.logger.warn "[RedmineQboBilling] Could not read customer #{customer.id}'s tax status: #{e.message}"
      true
    end

    # Whether the customer is known to be tax exempt (the synced flag only, never a QuickBooks lookup)
    def customer_exempt?(customer)
      customer.present? && customer[:taxable] == false
    end

    # A rate for the page: "7" or "7.25", or "" for none
    def format(rate)
      rate ? rate.to_d.round(4).to_s('F').sub(/\.?0+\z/, '') : ''
    end
  end
end
