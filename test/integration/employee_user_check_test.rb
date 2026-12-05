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

# Turning on "Keep employees in step with users" checks every user once; Check users now does it again
class EmployeeUserCheckTest < Redmine::IntegrationTest
  fixtures :users, :email_addresses

  def setup
    Setting.plugin_redmine_qbo = {}
    log_user('admin', 'admin')
  end

  def teardown
    Setting.clear_cache
  end

  def test_turning_the_setting_on_checks_every_user_once
    UserEmployeeJob.expects(:check_all).once.returns(link: 2, verify: 3)
    post '/settings/plugin/redmine_qbo', params: { settings: { employee_user_sync: '1' } }
    assert_redirected_to '/settings/plugin/redmine_qbo'
    assert RedmineQbo.employee_user_sync?
    assert_match '2 without an employee', flash[:notice]
    get '/settings/plugin/redmine_qbo'
    assert_response :success
    assert_select 'a[href="/employees/check_users"][data-method=post]', text: 'Check users now'

    # Saving again with it already on, or turning it off, checks nothing
    post '/settings/plugin/redmine_qbo', params: { settings: { employee_user_sync: '1' } }
    post '/settings/plugin/redmine_qbo', params: { settings: { sandbox: '1' } }
    assert_not RedmineQbo.employee_user_sync?
  end

  def test_check_users_now
    UserEmployeeJob.expects(:check_all).once.returns(link: 0, verify: 0)
    post '/employees/check_users'
    assert_response :redirect
    assert_match 'Checking users', flash[:notice]
  end

  def test_check_users_is_admin_only
    UserEmployeeJob.expects(:check_all).never
    reset!
    log_user('jsmith', 'jsmith')
    post '/employees/check_users'
    assert_response :forbidden
  end
end
