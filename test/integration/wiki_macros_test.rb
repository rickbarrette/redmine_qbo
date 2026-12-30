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

# The wiki toolbar's Insert button: its list of macros, and loading it on pages with a toolbar
class WikiMacrosTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :members, :member_roles, :roles, :enabled_modules, :trackers,
           :projects_trackers, :issue_statuses, :enumerations, :issues, :journals, :journal_details, :workflows,
           :wikis, :wiki_pages, :wiki_contents

  def macros
    RedmineQbo::WikiMacros.list
  end

  def test_lists_the_estimate_and_invoice_macros
    User.current = User.find(2)
    estimate = macros.find { |macro| macro[:example] == '{{estimate(1068)}}' }
    assert_equal ['{{estimate(', ')}}', nil], estimate.values_at(:before, :after, :fields)
    assert(macros.any? { |macro| macro[:before] == '{{invoice(' })
    assert_equal '{{customer}}', macros.find { |macro| macro[:before] == '{{customer}}' }[:example]
    assert(macros.none? { |macro| macro[:label].include?('ranslation missing') })
  end

  def test_nothing_for_anonymous_visitors
    User.current = User.anonymous
    assert_empty macros
  end

  def test_other_plugins_add_theirs_and_bad_entries_are_left_out
    User.current = User.find(2)
    results = [{ label: 'One', before: '{{one}}' }, [{ 'label' => 'Two', 'before' => '{{two(', 'after' => ')}}' }],
               nil, { label: 'No text' }, { label: 'Odd', before: '{{odd}}', fields: 'nope' }]
    Redmine::Hook.stubs(:call_hook).with(:qbo_wiki_macros, {}).returns(results)
    assert_equal ['{{one}}', '{{two()}}'], macros.last(2).pluck(:example)
    assert_equal RedmineQbo::WikiMacros.built_in.size + 2, macros.size
  end

  %w[common_mark textile].each do |formatting|
    define_method("test_loaded_after_the_toolbar_with_#{formatting}") do
      with_settings text_formatting: formatting do
        log_user('jsmith', 'jsmith')
        get '/issues/1'
        assert_response :success
        assert_equal 1, response.body.scan('var qboWikiMacros').size
        toolbar = response.body.index(%r{jstoolbar/#{formatting}[^"]*\.js})
        assert toolbar && toolbar < response.body.index(/wiki_macros[^"]*\.js/)
      end
    end
  end

  def test_not_loaded_without_a_toolbar
    log_user('jsmith', 'jsmith')
    get '/projects'
    assert_response :success
    assert_not_includes response.body, 'qboWikiMacros'
  end
end
