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

# The "QuickBooks isn't connected" bar across the top of every page
class QboConnectBannerTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :members, :member_roles, :roles, :issues, :trackers,
           :projects_trackers, :issue_statuses, :enabled_modules, :enumerations, :workflows

  def setup
    Qbo.delete_all
  end

  def connect
    Qbo.create!(oauth2_access_token: 'access', oauth2_refresh_token: 'refresh', realm_id: '123')
  end

  def test_admins_get_the_connect_button
    log_user('admin', 'admin')
    get '/projects'
    assert_select '#qbo-connect-banner', text: /QuickBooks isn't connected/
    assert_select '#qbo-connect-banner a[href=?]', '/qbo/authenticate', text: 'Connect to QuickBooks'
  end

  def test_staff_are_told_to_ask_an_admin
    log_user('jsmith', 'jsmith')
    get '/projects'
    assert_select '#qbo-connect-banner', text: /Ask an administrator to connect it/
    assert_select '#qbo-connect-banner a', 0
  end

  def test_no_banner_when_connected
    connect
    log_user('admin', 'admin')
    get '/projects'
    assert_select '#qbo-connect-banner', 0
  end

  def test_no_banner_for_anonymous_visitors
    get '/projects'
    assert_select '#qbo-connect-banner', 0
  end

  def test_no_banner_on_the_quickbooks_settings_page
    log_user('admin', 'admin')
    get '/settings/plugin/redmine_qbo'
    assert_response :success
    assert_select '#qbo-connect-banner', 0
  end
end
