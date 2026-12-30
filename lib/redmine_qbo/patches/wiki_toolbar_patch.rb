#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

module RedmineQbo
  module Patches
    # Adds the Insert button (see WikiMacros) to Redmine's wiki toolbar. The toolbar's scripts are loaded after the
    # view_layouts_base_html_head hook, and only on pages with a toolbar, so ours are added right behind them.
    module WikiToolbarPatch
      def heads_for_wiki_formatter
        super
        return if @heads_for_qbo_wiki_macros_included

        @heads_for_qbo_wiki_macros_included = true
        macros = RedmineQbo::WikiMacros.list
        return if macros.empty?

        content_for :header_tags do
          javascript_tag("var qboWikiMacros = #{{ title: l(:label_wiki_macros_insert), macros: macros }.to_json};") +
            javascript_include_tag('wiki_macros', plugin: :redmine_qbo) +
            stylesheet_link_tag('wiki_macros', plugin: :redmine_qbo)
        end
      end
    end
  end
end
