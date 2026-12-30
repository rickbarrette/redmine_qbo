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

# Values from QuickBooks kept between pages and refreshed in the background (KeptValue), here the company's settings
class KeptValueTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  Kept = RedmineQboBilling::KeptValue
  Company = RedmineQboBilling::Company
  SalesTax = RedmineQboBilling::SalesTax

  def setup
    @adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    @dir = Dir.mktmpdir
    # Production's store
    Rails.stubs(:cache).returns(ActiveSupport::Cache::FileStore.new(@dir))
    @old = { custom_fields: [{ id: 1, name: 'VIN' }], estimate_message: 'Old' }
    @new = @old.merge(estimate_message: 'New')
  end

  def teardown
    ActiveJob::Base.queue_adapter = @adapter
    FileUtils.rm_rf(@dir)
  end

  def queued
    ActiveJob::Base.queue_adapter.enqueued_jobs.size
  end

  def new_page
    RedmineQboBilling::PageMemo.reset
  end

  def test_looked_up_once_and_kept
    Company.expects(:fetch_settings).once.returns(@old)
    2.times { assert_equal 'Old', Company.estimate_message }
    new_page
    assert_equal 'Old', Company.estimate_message
    assert_equal 0, queued
  end

  def test_looked_up_once_per_page_without_a_cache_or_quickbooks
    Rails.stubs(:cache).returns(ActiveSupport::Cache::NullStore.new)
    Company.expects(:fetch_settings).twice.returns(nil)
    2.times { assert_equal({}, Company.settings) }
    new_page
    assert_equal({}, Company.settings)
  end

  def test_an_old_value_is_shown_while_it_is_refreshed
    Company.stubs(:fetch_settings).returns(@old)
    Company.settings
    travel 2.hours do
      Company.stubs(:fetch_settings).returns(@new)
      2.times do
        new_page
        assert_equal 'Old', Company.estimate_message
      end
      assert_equal 1, queued
      QboKeptValueJob.new.perform('RedmineQboBilling::Company')
      new_page
      assert_equal 'New', Company.estimate_message
      assert_equal 1, queued
    end
  end

  def test_a_failed_refresh_keeps_the_value_and_is_queued_again_later
    Company.stubs(:fetch_settings).returns(@old)
    Company.settings
    travel 2.hours do
      Company.stubs(:fetch_settings).returns(nil)
      new_page
      Company.settings
      QboKeptValueJob.new.perform('RedmineQboBilling::Company')
    end
    travel(2.hours + 2.minutes) do
      new_page
      assert_equal 'Old', Company.estimate_message
      assert_equal 2, queued
    end
  end

  def test_no_tax_rate_found_does_not_replace_the_kept_one
    SalesTax.stubs(:learn_rate).returns(BigDecimal('7'))
    assert_equal 7, SalesTax.learned_rate
    SalesTax.stubs(:learn_rate).returns(nil)
    QboKeptValueJob.new.perform('RedmineQboBilling::SalesTax')
    new_page
    assert_equal 7, SalesTax.learned_rate
  end

  def test_refresh_and_a_new_connection_forget_the_value
    Company.stubs(:fetch_settings).returns(@old)
    Company.settings
    Company.stubs(:fetch_settings).returns(@new)
    assert_equal 'New', Company.refresh![:estimate_message]
    Qbo.any_instance.stubs(:refresh_token!)
    Company.stubs(:fetch_settings).returns(@old)
    QboConnectionService.replace!(token: 't', refresh_token: 'r', realm_id: '999')
    assert_equal 'Old', Company.estimate_message
  end

  def test_the_job_only_takes_known_values
    assert_raises(ArgumentError) { QboKeptValueJob.new.perform('Kernel') }
  end
end
