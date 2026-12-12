#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

require File.expand_path('../test_helper', __dir__)

# Our Customer and Billed columns come on top of Redmine's own, which include custom fields and spent time
class QueryColumnsTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :members, :member_roles, :roles, :trackers, :projects_trackers,
           :enabled_modules, :custom_fields, :custom_fields_projects, :custom_fields_trackers

  def setup
    User.current = User.find(1)
  end

  def test_issue_columns_keep_redmines_own
    names = IssueQuery.new.available_columns.map(&:name)
    assert_includes names, :customer
    assert_includes names, :spent_hours
    assert IssueQuery.new.available_columns.any? { |c| c.is_a?(QueryCustomFieldColumn) }
    assert_equal names.uniq, names
  end

  def test_time_entry_columns_keep_redmines_own
    columns = TimeEntryQuery.new.available_columns
    assert_includes columns.map(&:name), :billed
    assert columns.any? { |c| c.is_a?(QueryCustomFieldColumn) }
  end

  def test_the_list_is_built_once
    query = IssueQuery.new
    assert_same query.available_columns, query.available_columns
  end
end
