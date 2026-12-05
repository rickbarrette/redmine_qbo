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
  # The wiki macros that show the plugins' staff docs (see Docs)
  module DocMacros
    def self.register
      Redmine::WikiFormatting::Macros.register do
        desc "Shows a page of the QuickBooks plugins' staff guide. Example:\n\n" \
             "{{qbo_doc(qbo/invoices)}}\n\n" \
             "{{qbo_doc_index}} lists every page."
        macro :qbo_doc do |_obj, args|
          id = args.first.to_s.strip
          page = RedmineQbo::Docs.find(id)
          raise "QuickBooks guide page not found: #{id}" unless page

          @qbo_docs_shown ||= []
          raise "#{id} shows itself" if @qbo_docs_shown.include?(page.id)

          @qbo_docs_shown << page.id
          begin
            (@qbo_doc_renderer ||= RedmineQbo::Docs::Renderer.new(self)).doc(page)
          ensure
            @qbo_docs_shown.pop
          end
        end

        desc "Shows a figure from the QuickBooks plugins' settings, as used in their staff guide. Example:\n\n" \
             "{{qbo_value(bonus.goal_hours)}}"
        macro :qbo_value do |_obj, args|
          name = args.first.to_s.strip
          value = (@qbo_doc_renderer ||= RedmineQbo::Docs::Renderer.new(self)).value(name)
          raise "Unknown QuickBooks setting: #{name}" if value.nil?

          ERB::Util.html_escape(value)
        end

        desc "Lists the pages of the QuickBooks plugins' staff guide, linked to the wiki pages that show them " \
             "(see qbo_doc). Example:\n\n" \
             "{{qbo_doc_index}} -- every plugin's pages\n" \
             "{{qbo_doc_index(vehicles)}} -- one plugin's pages"
        macro :qbo_doc_index do |_obj, args|
          (@qbo_doc_renderer ||= RedmineQbo::Docs::Renderer.new(self)).index(args.first.to_s.strip.presence)
        end
      end
    end
  end
end
