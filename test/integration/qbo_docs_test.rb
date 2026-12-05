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

# QboDocsController: the staff guide's pages in a project's wiki
class QboDocsTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :members, :member_roles, :roles, :enabled_modules,
           :wikis, :wiki_pages, :wiki_contents

  def setup
    Setting.text_formatting = 'common_mark'
  end

  def test_a_guide_page_shows_in_the_wiki_with_its_neighbours
    get '/projects/ecookbook/guide/qbo/estimates'
    assert_response :success

    assert_select '#main-menu a.wiki.selected'
    assert_select 'div.wiki h1', text: /\AEstimates/
    assert_select '.qbo-doc-pager a[href=?]', '/projects/ecookbook/guide/qbo/work-orders', text: /Work orders/
    assert_select '.qbo-doc-pager a[href=?]', '/projects/ecookbook/guide/qbo/issues-from-estimates'
    assert_select '#sidebar .qbo-doc-index li a', RedmineQbo::Docs.source('qbo').pages.size
  end

  def test_the_guide_lists_every_page
    get '/projects/ecookbook/guide'
    assert_response :success
    assert_select 'div.wiki .qbo-doc-index li a[href=?]', '/projects/ecookbook/guide/qbo/overview'
  end

  def test_an_unknown_page_is_not_found
    get '/projects/ecookbook/guide/qbo/nope'
    assert_response :not_found
  end

  def test_only_users_who_can_read_the_wiki
    Project.find(1).update!(is_public: false)
    get '/projects/ecookbook/guide/qbo/estimates'
    assert_response :redirect # to the login page

    log_user('jsmith', 'jsmith') # a member: may read the wiki
    get '/projects/ecookbook/guide/qbo/estimates'
    assert_response :success
  end

  def test_not_without_the_wiki_module
    Project.find(1).disable_module!(:wiki)
    log_user('jsmith', 'jsmith')
    get '/projects/ecookbook/guide/qbo/estimates'
    assert_response :forbidden
  end
end
