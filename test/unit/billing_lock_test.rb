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

class BillingLockTest < ActiveSupport::TestCase
  def setup
    @issue = Issue.find(1)
    # Another server process' connection
    @other = ActiveRecord::Base.connection_db_config.new_connection
    skip unless @other.supports_advisory_locks?
  end

  def teardown
    @other&.disconnect!
  end

  def key(issue, kind)
    RedmineQbo::BillingLock.key_for(ActiveRecord::Base.connection, issue, kind)
  end

  def test_one_billing_of_an_issue_at_a_time
    assert @other.get_advisory_lock(key(@issue, 'time'))
    assert_raises(RedmineQbo::BillingLock::Busy) do
      RedmineQbo::BillingLock.with(@issue, 'time', wait: 0) { flunk 'ran while billed elsewhere' }
    end
    # Other issues, and what else is billed on this one, aren't held up
    assert_equal :ran, RedmineQbo::BillingLock.with(Issue.find(2), 'time', wait: 0) { :ran }
    assert_equal :ran, RedmineQbo::BillingLock.with(@issue, 'line items', wait: 0) { :ran }

    @other.release_advisory_lock(key(@issue, 'time'))
    assert_equal :ran, RedmineQbo::BillingLock.with(@issue, 'time', wait: 0) { :ran }
  end

  def test_released_after_an_error
    assert_raises(RuntimeError) { RedmineQbo::BillingLock.with(@issue, 'time') { raise 'QuickBooks is down' } }
    assert @other.get_advisory_lock(key(@issue, 'time'))
  end

  def test_no_transaction_while_it_runs
    before = ActiveRecord::Base.connection.open_transactions
    RedmineQbo::BillingLock.with(@issue, 'time') do
      assert_equal before, ActiveRecord::Base.connection.open_transactions
      assert_not @other.get_advisory_lock(key(@issue, 'time'))
    end
  end
end
