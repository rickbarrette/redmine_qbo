#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

require File.expand_path('../test_helper', __dir__)

class SalesTaxTest < ActiveSupport::TestCase
  SalesTax = RedmineQboBilling::SalesTax

  def setup
    @settings = Setting.plugin_redmine_qbo
    SalesTax.forget!
  end

  def teardown
    Setting.plugin_redmine_qbo = @settings
    SalesTax.forget!
  end

  def tax_line(percent: nil, taxable: nil, amount: nil)
    detail = Quickbooks::Model::TaxLineDetail.new
    detail.tax_percent = percent
    detail.net_amount_taxable = taxable
    line = Quickbooks::Model::TaxLine.new
    line.amount = amount
    line.tax_line_detail = detail
    line
  end

  def document(total_tax, lines)
    detail = Quickbooks::Model::TransactionTaxDetail.new
    detail.total_tax = total_tax
    detail.lines = lines
    invoice = Quickbooks::Model::Invoice.new
    invoice.txn_tax_detail = detail
    invoice
  end

  def use_setting(value)
    Setting.plugin_redmine_qbo = (@settings || {}).merge('sales_tax_rate' => value)
  end

  def test_rate_of_adds_tax_line_percents
    remote = document(BigDecimal('8.25'), [tax_line(percent: 7, taxable: 100), tax_line(percent: BigDecimal('1.25'), taxable: 100)])
    assert_equal BigDecimal('8.25'), SalesTax.rate_of(remote)
  end

  def test_rate_of_falls_back_to_tax_over_taxed_amount
    remote = document(BigDecimal('14'), [tax_line(taxable: 200)])
    assert_equal BigDecimal('7'), SalesTax.rate_of(remote)
  end

  def test_rate_of_untaxed_document
    assert_nil SalesTax.rate_of(document(0, []))
    assert_nil SalesTax.rate_of(Quickbooks::Model::Invoice.new)
    assert_nil SalesTax.rate_of(document(0, [tax_line(percent: 0, taxable: 0)]))
  end

  def test_override_rate
    use_setting(' 7.5% ')
    assert_equal BigDecimal('7.5'), SalesTax.override_rate
    use_setting('')
    assert_nil SalesTax.override_rate
    use_setting('abc')
    assert_nil SalesTax.override_rate
    use_setting('0')
    assert_nil SalesTax.override_rate
  end

  def test_setting_overrides_learned_rate
    SalesTax.stubs(:learn_rate).returns(BigDecimal('7'))
    use_setting('6.35')
    assert_equal BigDecimal('6.35'), SalesTax.default_rate
    use_setting('')
    assert_equal BigDecimal('7'), SalesTax.default_rate
  end

  def taxed(model, id, date, tax, updated: Time.utc(2026, 12, 1))
    model.where(id: id).delete_all
    model.create!(id: id, doc_number: "T#{id}", customer_id: 9101, txn_date: date, tax_amount: tax).tap do |doc|
      doc.update_column(:updated_at, updated)
    end
  end

  def test_learned_rate_from_latest_taxed_document
    taxed(Invoice, 9401, Date.new(2026, 12, 1), 7)
    taxed(Invoice, 9402, Date.new(2026, 12, 5), 0)
    taxed(Estimate, 9403, Date.new(2026, 12, 3), 3)
    # Only the latest taxed document (here an estimate) is read from QuickBooks, and only once (cached; the
    # test environment doesn't cache)
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
    SalesTax.expects(:fetch).with { |doc| doc.is_a?(Estimate) && doc.id == 9403 }.once
            .returns(document(3, [tax_line(percent: 6, taxable: 50)]))
    assert_equal BigDecimal('6'), SalesTax.learned_rate
    assert_equal BigDecimal('6'), SalesTax.learned_rate
  ensure
    Invoice.where(id: [9401, 9402]).delete_all
    Estimate.where(id: 9403).delete_all
  end

  def test_learned_rate_same_day_goes_by_last_saved
    taxed(Estimate, 9403, Date.new(2026, 12, 3), 3, updated: Time.utc(2026, 12, 3, 9))
    taxed(Invoice, 9401, Date.new(2026, 12, 3), 7, updated: Time.utc(2026, 12, 3, 10))
    SalesTax.expects(:fetch).with { |doc| doc.is_a?(Invoice) && doc.id == 9401 }.once
            .returns(document(7, [tax_line(percent: 7, taxable: 100)]))
    assert_equal BigDecimal('7'), SalesTax.learn_rate
  ensure
    Invoice.where(id: 9401).delete_all
    Estimate.where(id: 9403).delete_all
  end

  def test_learned_rate_skips_unreadable_documents
    taxed(Invoice, 9401, Date.new(2026, 12, 1), 7)
    taxed(Invoice, 9403, Date.new(2026, 12, 3), 3)
    SalesTax.stubs(:fetch).with { |doc| doc.id == 9403 }.raises(StandardError, 'gone')
    SalesTax.stubs(:fetch).with { |doc| doc.id == 9401 }.returns(document(7, [tax_line(percent: 7, taxable: 100)]))
    assert_equal BigDecimal('7'), SalesTax.learn_rate
  ensure
    Invoice.where(id: [9401, 9403]).delete_all
  end

  def test_fetch_reads_from_the_documents_service
    estimate = Estimate.new(id: 9403)
    invoice = Invoice.new(id: 9401)
    estimates = mock('estimate service')
    estimates.expects(:fetch_by_id).with(9403).returns(:estimate)
    invoices = mock('invoice service')
    invoices.expects(:fetch_by_id).with(9401).returns(:invoice)
    RedmineQboBilling::QboEstimateService.define_singleton_method(:with_service) { |&block| block.call(estimates) }
    RedmineQboBilling::QboInvoiceService.define_singleton_method(:with_service) { |&block| block.call(invoices) }
    assert_equal :estimate, SalesTax.fetch(estimate)
    assert_equal :invoice, SalesTax.fetch(invoice)
  ensure
    RedmineQboBilling::QboEstimateService.singleton_class.send(:remove_method, :with_service)
    RedmineQboBilling::QboInvoiceService.singleton_class.send(:remove_method, :with_service)
  end

  def test_learned_rate_none
    Invoice.where('tax_amount > 0').delete_all
    Estimate.where('tax_amount > 0').delete_all
    assert_nil SalesTax.learned_rate
  end

  def test_customer_taxable
    customer = Customer.new
    customer.stubs(:details).returns(Quickbooks::Model::Customer.new.tap { |c| c.taxable = 'false' })
    assert_not SalesTax.customer_taxable?(customer)
    customer.stubs(:details).returns(Quickbooks::Model::Customer.new.tap { |c| c.taxable = 'true' })
    assert SalesTax.customer_taxable?(customer)
    customer.stubs(:details).returns(Quickbooks::Model::Customer.new)
    assert SalesTax.customer_taxable?(customer)
    customer.stubs(:details).raises(StandardError, 'offline')
    assert SalesTax.customer_taxable?(customer)
    assert SalesTax.customer_taxable?(nil)
  end

  def test_customer_taxable_uses_the_synced_flag
    customer = Customer.new(taxable: false)
    customer.expects(:details).never
    assert_not SalesTax.customer_taxable?(customer)
    assert SalesTax.customer_exempt?(customer)
    customer.taxable = true
    assert SalesTax.customer_taxable?(customer)
    assert_not SalesTax.customer_exempt?(customer)
    assert_not SalesTax.customer_exempt?(Customer.new)
    assert_not SalesTax.customer_exempt?(nil)
  end

  def test_format
    assert_equal '7', SalesTax.format(BigDecimal('7'))
    assert_equal '7.25', SalesTax.format(BigDecimal('7.2500'))
    assert_equal '', SalesTax.format(nil)
  end
end
