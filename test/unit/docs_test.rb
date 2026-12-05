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

# The staff guide in doc/ and the {{qbo_doc}} / {{qbo_doc_index}} wiki macros
class DocsTest < Redmine::HelperTest
  include ERB::Util

  fixtures :projects, :users, :email_addresses, :members, :member_roles, :roles, :enabled_modules,
           :wikis, :wiki_pages, :wiki_contents

  def setup
    super
    Setting.text_formatting = 'common_mark'
    @project = Project.find(1)
    User.current = User.find(1) # admin
  end

  def show_doc_on(title, id)
    page = WikiPage.new(wiki: @project.wiki, title: title)
    page.content = WikiContent.new(text: "{{qbo_doc(#{id})}}", author: User.find(1))
    page.save!
    page
  end

  # ---- Docs ----

  def test_pages_are_ordered_by_number_and_named_without_it
    pages = RedmineQbo::Docs.source('qbo').pages
    assert_equal 'overview', pages.first.name
    assert_equal 'troubleshooting', pages.last.name
    assert_equal 'Estimates', RedmineQbo::Docs.find('qbo/estimates').title
  end

  def test_find_rejects_bad_ids
    ['qbo', 'qbo/../init', '../qbo/estimates', 'qbo/Estimates', 'nope/estimates', 'qbo/nope', ''].each do |id|
      assert_nil RedmineQbo::Docs.find(id), id
    end
  end

  # Every page has a title, every extension adds to a page that exists, and their links to other pages point at
  # pages that exist
  def test_shipped_pages_link_to_pages_that_exist
    RedmineQbo::Docs.sources.each do |source|
      extensions = Dir.glob(File.join(source.path, 'extends', '*', '*.md')).map do |file|
        target = "#{File.basename(File.dirname(file))}/#{File.basename(file, '.md')}"
        assert RedmineQbo::Docs.find(target), "#{source.name} extends #{target}, which doesn't exist"
        RedmineQbo::Docs::Page.new(source: source, name: "extends #{target}", file: file)
      end
      source.pages.each { |page| assert_match(/\A# \S/, page.text, "#{page.id} starts with its title") }
      (source.pages + extensions).each do |page|
        refute_match(/\]\(sop:/, page.text, "#{page.id} links to a shop's own procedures")
        page.text.scan(RedmineQbo::Docs::Renderer::LINK).each do |(_label, target)|
          path = target.split('#').first
          id = if path.start_with?('doc:') then path.delete_prefix('doc:')
               elsif (match = RedmineQbo::Docs::FILE.match(path)) then "#{source.name}/#{match[2]}"
               end
          assert RedmineQbo::Docs.find(id), "#{page.id} links to #{target}" if id
        end
      end
    end
  end

  def test_a_plugin_adds_its_docs_through_the_hook
    source = RedmineQbo::Docs.source_from(name: 'vehicles', title: 'Vehicles', plugin: :redmine_qbo, position: 20)
    assert_equal File.join(Redmine::Plugin.find(:redmine_qbo).directory, 'doc'), source.path
    assert_equal 20, source.position

    assert_nil RedmineQbo::Docs.source_from(name: '../x', plugin: :redmine_qbo)
    assert_nil RedmineQbo::Docs.source_from(name: 'gone', plugin: :not_installed)
    assert_nil RedmineQbo::Docs.source_from('not a hash')
  end

  # ---- {{qbo_doc}} ----

  def test_a_doc_links_to_the_wiki_pages_that_show_other_docs
    show_doc_on('Customer_guide', 'qbo/customers')
    html = textilizable('{{qbo_doc(qbo/overview)}}')

    assert_select_in html, 'div.qbo-doc h1', text: /QuickBooks in Redmine/
    assert_select_in html, 'a[href=?]', '/projects/ecookbook/wiki/Customer_guide', text: 'customer'
    # No wiki page shows the estimates page: it links to the guide's own page in this project
    assert_select_in html, 'a[href=?]', '/projects/ecookbook/guide/qbo/estimates', text: 'estimate'
  end

  def test_anchors_go_to_redmines_heading_anchors
    html = textilizable('{{qbo_doc(qbo/payments)}}')
    # [Deposits](#deposits) on the page itself, and a link into another page
    assert_select_in html, 'a[href=?]', '#Deposits'
    assert_select_in html, 'a[href=?]', '/projects/ecookbook/guide/qbo/invoices#Deposits-and-credit'
  end

  def test_an_unknown_doc_shows_an_error
    assert_includes textilizable('{{qbo_doc(qbo/nope)}}'), 'QuickBooks guide page not found: qbo/nope'
  end

  def test_images_come_from_the_plugin_assets_only
    page = RedmineQbo::Docs.find('qbo/overview')
    renderer = RedmineQbo::Docs::Renderer.new(self)

    html = renderer.send(:rewrite_images, '![Icons](../assets/images/icons.svg)', page)
    assert_match %r{\A!\[Icons\]\(/[^)]*plugin_assets/redmine_qbo/images/icons[^)]*\.svg\)\z}, html
    assert_equal 'Secrets', renderer.send(:rewrite_images, '![Secrets](../init.rb)', page)
  end

  # ---- Extensions: other plugins' sections on a page ----

  def with_extension(text)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, 'extends', 'qbo'))
      File.write(File.join(dir, '01-addon.md'), "# Add-on\n")
      File.write(File.join(dir, 'extends', 'qbo', 'invoices.md'), text)
      addon = RedmineQbo::Docs::Source.new(name: 'addon', title: 'Add-on', plugin: :redmine_qbo, path: dir, position: 50)
      qbo = RedmineQbo::Docs.source('qbo')
      RedmineQbo::Docs.stubs(:sources).returns([qbo, addon])
      yield addon
    end
  end

  def test_an_installed_plugin_adds_its_section_to_another_plugins_page
    with_extension("## Add-on fields\n\nSee [the add-on](01-addon.md) and [payments](doc:qbo/payments).\n") do
      html = textilizable('{{qbo_doc(qbo/invoices)}}')

      assert_select_in html, 'div.qbo-doc > div.qbo-doc-extension h2', text: /Add-on fields/
      # Its links are its own plugin's: 01-addon.md is the add-on's page, not redmine_qbo's
      assert_select_in html, 'div.qbo-doc-extension a[href=?]', '/projects/ecookbook/guide/addon/addon'
      assert_select_in html, 'div.qbo-doc-extension a[href=?]', '/projects/ecookbook/guide/qbo/payments'
      # Only on that page, and never on its own source's pages
      assert_select_in textilizable('{{qbo_doc(qbo/payments)}}'), 'div.qbo-doc-extension', count: 0
    end
  end

  def test_a_page_without_extensions_has_none
    assert_empty RedmineQbo::Docs.extensions(RedmineQbo::Docs.find('qbo/overview'))
  end

  # ---- {{qbo_value}} ----

  def test_a_value_shows_a_plugins_setting
    RedmineQbo::Docs.stubs(:values).returns('bonus.goal_hours' => '110', 'odd' => '<b>x</b>')

    assert_includes textilizable('Goal: {{qbo_value(bonus.goal_hours)}} hours'), 'Goal: 110 hours'
    assert_includes textilizable('{{qbo_value(odd)}}'), '&lt;b&gt;x&lt;/b&gt;'
    assert_includes textilizable('{{qbo_value(nope)}}'), 'Unknown QuickBooks setting: nope'
  end

  def test_values_merge_every_plugins_hash
    Redmine::Hook.stubs(:call_hook).with(:qbo_doc_values, {}).returns([{ 'a.one' => 1 }, nil, { a_two: '2', 'a.one' => 'later' }])
    assert_equal({ 'a.one' => '1', 'a_two' => '2' }, RedmineQbo::Docs.values)
  end

  # ---- {{qbo_doc_index}} ----

  def test_the_index_links_wiki_pages_that_show_docs_and_the_guide_for_the_rest
    show_doc_on('Customer_guide', 'qbo/customers')
    html = textilizable('{{qbo_doc_index}}')

    assert_select_in html, 'div.qbo-doc-index h3', text: /\AQuickBooks/
    assert_select_in html, 'li a[href=?]', '/projects/ecookbook/wiki/Customer_guide', text: 'Customers'
    assert_select_in html, 'li a[href=?]', '/projects/ecookbook/guide/qbo/estimates', text: 'Estimates'
  end

  def test_nothing_is_linked_for_users_who_cant_read_the_wiki
    show_doc_on('Customer_guide', 'qbo/customers')
    @project.update!(is_public: false)
    User.current = User.anonymous
    html = textilizable('{{qbo_doc_index(qbo)}}')

    assert_select_in html, 'li', text: 'Estimates'
    assert_select_in html, 'li a', count: 0
  end
end
