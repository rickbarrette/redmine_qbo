#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

module RedmineQbo
  # Staff documentation shipped as Markdown files in a plugin's doc/ folder, shown in the wiki with
  # {{qbo_doc(qbo/invoices)}} and listed with {{qbo_doc_index}} (see DocMacros). The wiki page only holds the
  # macro, so the text always matches the installed plugin.
  #
  # redmine_qbo's own pages are the "qbo" source. Companion plugins add theirs through the :qbo_docs hook:
  #
  #   def qbo_docs(_context = {})
  #     { name: 'vehicles', title: 'Vehicles', plugin: :redmine_qbo_vehicles, position: 20 }
  #   end
  #
  # which reads redmine_qbo_vehicles/doc/*.md (give path: for another folder).
  #
  # Files are named [NN-]page.md, e.g. 03-estimates.md: the number orders the index and is left out of the
  # page's name (qbo/estimates). The first "# Heading" is the page's title. In a page:
  # * [Invoices](06-invoices.md) or [Invoices](invoices.md#voiding) links to a page of the same source, and
  #   [Vehicles](doc:vehicles/intake) to another source's; see Renderer#url for where the link goes
  # * {{qbo_value(bonus.goal_hours)}} shows a figure from a plugin's settings (see Docs.values)
  # * ![Editor](../assets/images/docs/editor.png) shows an image from the plugin's assets folder (paths
  #   relative to the doc file, so they preview in the repository too)
  #
  # A plugin adds to another plugin's page with doc/extends/<source>/<page>.md, e.g. redmine_qbo_vehicles'
  # doc/extends/qbo/invoices.md: shown at the end of redmine_qbo's Invoices page while the plugin is installed,
  # so a page only describes its own plugin. Its links and images work as in the plugin's own pages.
  module Docs
    NAME = /\A[a-z0-9][a-z0-9_-]*\z/
    FILE = /\A(?:(\d+)-)?([a-z0-9][a-z0-9_-]*)\.md\z/
    # Where a wiki page shows a doc: {{qbo_doc(qbo/invoices)}}
    EMBED = /\{\{\s*qbo_doc\(\s*([a-z0-9_-]+\/[a-z0-9_-]+)\s*\)\s*\}\}/

    Source = Struct.new(:name, :title, :plugin, :path, :position, keyword_init: true) do
      def pages
        return [] unless path && File.directory?(path)

        Dir.children(path).filter_map do |file|
          match = FILE.match(file)
          Page.new(source: self, name: match[2], file: File.join(path, file), position: match[1]&.to_i) if match
        end.sort_by { |page| [page.position || Float::INFINITY, page.name] }
      end

      def page(name)
        pages.find { |page| page.name == name }
      end

      # What this source adds to another source's page (doc/extends/<source>/<page>.md), or nil
      def extension(page)
        return if page.source.name == name || path.nil?

        file = File.join(path, 'extends', page.source.name, "#{page.name}.md")
        Page.new(source: self, name: page.name, file: file, position: position) if File.file?(file)
      end

      # The plugin's assets folder, which Redmine serves at plugin_assets/<plugin>/
      def assets_path
        plugin_record = Redmine::Plugin.registered_plugins[plugin.to_sym] if plugin
        plugin_record && File.join(plugin_record.directory, 'assets')
      end
    end

    Page = Struct.new(:source, :name, :file, :position, keyword_init: true) do
      def id
        "#{source.name}/#{name}"
      end

      def text
        @text ||= File.read(file, encoding: 'UTF-8')
      end

      def title
        text[/^#[ \t]+(.+?)[ \t#]*$/, 1] || name.tr('_-', ' ').capitalize
      end
    end

    module_function

    def sources
      list = [Source.new(name: 'qbo', title: 'QuickBooks', plugin: :redmine_qbo,
                         path: File.expand_path('../../doc', __dir__), position: 0)]
      Redmine::Hook.call_hook(:qbo_docs, {}).flatten.each do |result|
        source = source_from(result)
        list << source if source && list.none? { |known| known.name == source.name }
      end
      list.sort_by { |source| [source.position, source.title] }
    end

    # Figures from the plugins' settings for {{qbo_value(name)}}, e.g. "bonus.goal_hours" => "110". Plugins give
    # theirs, formatted for reading, through the :qbo_doc_values hook ({ 'bonus.goal_hours' => '110', ... }).
    def values
      Redmine::Hook.call_hook(:qbo_doc_values, {}).each_with_object({}) do |result, all|
        result.each { |name, value| all[name.to_s] ||= value.to_s } if result.is_a?(Hash)
      end
    end

    # The other plugins' sections for a page (see Source#extension), in the index's order
    def extensions(page)
      sources.filter_map { |source| source.extension(page) }
    end

    def source(name)
      sources.find { |source| source.name == name }
    end

    # A page from its id ("qbo/invoices"), or nil
    def find(id)
      source_name, page_name = id.to_s.strip.split('/', 2)
      return unless source_name.to_s.match?(NAME) && page_name.to_s.match?(NAME)

      source(source_name)&.page(page_name)
    end

    def source_from(result)
      return unless result.is_a?(Hash)

      result = result.symbolize_keys
      name = result[:name].to_s
      return unless name.match?(NAME)

      plugin = result[:plugin]&.to_sym
      path = result[:path].presence&.to_s
      path ||= File.join(Redmine::Plugin.registered_plugins[plugin].directory, 'doc') if plugin && Redmine::Plugin.registered_plugins[plugin]
      return unless path

      Source.new(name: name, title: result[:title].presence || name.capitalize, plugin: plugin, path: path,
                 position: result[:position].to_i.nonzero? || 100)
    end

    # Renders docs in a view (the wiki macro's context). One per page view: it finds the wiki pages that show
    # docs once, for the links.
    class Renderer
      LINK = /(?<!!)\[([^\]\n]+)\]\(([^)\s]+)\)/
      IMAGE = /!\[([^\]\n]*)\]\(([^)\s]+)\)/

      def initialize(view, user: User.current)
        @view = view
        @user = user
      end

      # The page, then what other installed plugins add to it (Docs.extensions)
      def doc(page)
        parts = [render(page)] + Docs.extensions(page).map do |extension|
          @view.content_tag(:div, render(extension), class: 'qbo-doc-extension')
        end
        @view.content_tag(:div, @view.safe_join(parts), class: 'qbo-doc')
      end

      # Every source's pages (or one source's), linked to where each is shown (see #url)
      def index(only = nil)
        sources = Docs.sources.select { |source| only.blank? || source.name == only }
        sources.filter_map do |source|
          pages = source.pages
          next if pages.empty?

          items = pages.map do |page|
            href = url(page.id)
            @view.content_tag(:li, href ? @view.link_to(page.title, href) : page.title)
          end
          @view.content_tag(:div, @view.safe_join([@view.content_tag(:h3, source.title), @view.content_tag(:ul, @view.safe_join(items))]),
                            class: 'qbo-doc-index')
        end.then { |blocks| @view.safe_join(blocks) }
      end

      # Where a doc is read: the wiki page that shows it with {{qbo_doc}} (e.g. with the shop's own notes
      # around it), otherwise its page in the current project's wiki (QboDocsController). Nil outside a
      # project whose wiki the user may read, with no wiki page showing it.
      def url(id)
        return @view.project_wiki_page_path(embeds[id].project, embeds[id].title) if embeds[id]

        source_name, page_name = id.split('/', 2)
        project = @view.instance_variable_get(:@project)
        return unless project && @user.allowed_to?(:view_wiki_pages, project)

        @view.project_qbo_doc_path(project, source_name, page_name)
      end

      # A {{qbo_value(name)}}'s figure (the macro's work, kept here so a page reads the settings once)
      def value(name)
        (@values ||= Docs.values)[name]
      end

      # The wiki page showing each doc, by its id: the first one found in the current project, otherwise
      # the first anywhere the user may read the wiki
      def embeds
        @embeds ||= begin
          current = @view.instance_variable_get(:@project)
          pages = WikiPage.joins(:content, wiki: :project)
                          .where("#{WikiContent.table_name}.text LIKE ?", '%qbo_doc(%')
                          .where(Project.allowed_to_condition(@user, :view_wiki_pages))
                          .includes(:content, wiki: :project).order(:id).to_a
          pages = pages.partition { |page| current && page.project == current }.flatten
          pages.each_with_object({}) do |page, map|
            page.content.text.to_s.scan(EMBED).each { |(id)| map[id] ||= page }
          end
        end
      end

      private

      def render(page)
        @view.textilizable(rewrite_links(rewrite_images(page.text, page), page))
      end

      def rewrite_links(text, page)
        text.gsub(LINK) do
          label, target = Regexp.last_match(1), Regexp.last_match(2)
          # A heading on this page
          next "[#{label}](##{anchor_on(Docs.find(page.id) || page, target.delete_prefix('#'))})" if target.start_with?('#')

          id, anchor = doc_target(target, page)
          next Regexp.last_match(0) unless id

          linked = Docs.find(id)
          href = linked && url(id)
          anchor = "##{anchor_on(linked, anchor.delete_prefix('#'))}" if href && anchor
          href ? "[#{label}](#{href}#{anchor})" : label
        end
      end

      # Redmine's anchor for a heading of the page (or of what other plugins add to it), from the anchor the doc
      # links with: Redmine keeps the heading's capitals ("Deposits-and-credit"), while Markdown previews
      # elsewhere lowercase it ("deposits-and-credit"). Unknown anchors are kept as written.
      def anchor_on(page, anchor)
        key = anchor.downcase
        headings = ([page] + Docs.extensions(page)).flat_map { |part| part.text.scan(/^#+[ \t]+(.+?)[ \t#]*$/).flatten }
        headings.map { |heading| @view.sanitize_anchor_name(heading) }.find { |name| name.downcase == key } || anchor
      end

      # [id, "#anchor"] for a link to a doc, nil for any other link
      def doc_target(target, page)
        path, anchor = target.split('#', 2)
        anchor = anchor ? "##{anchor}" : nil
        if path.start_with?('doc:')
          [path.delete_prefix('doc:'), anchor]
        elsif (match = FILE.match(path))
          ["#{page.source.name}/#{match[2]}", anchor]
        end
      end

      def rewrite_images(text, page)
        text.gsub(IMAGE) do
          alt, target = Regexp.last_match(1), Regexp.last_match(2)
          next Regexp.last_match(0) if target.match?(%r{\A(?:[a-z]+:)?//}i)

          src = asset_path(target, page)
          src ? "![#{alt}](#{src})" : alt
        end
      end

      def asset_path(target, page)
        assets = page.source.assets_path
        return unless assets

        file = File.expand_path(target, File.dirname(page.file))
        return unless file.start_with?("#{assets}/") && File.file?(file)

        @view.image_path("plugin_assets/#{page.source.plugin}/#{file.delete_prefix("#{assets}/")}")
      end
    end
  end
end
