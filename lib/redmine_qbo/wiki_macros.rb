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
  # The macros offered by the wiki toolbar's Insert button (assets/javascripts/wiki_macros.js), so nobody has to
  # remember how they're written. Other plugins add theirs through the :qbo_wiki_macros hook:
  #
  #   def qbo_wiki_macros(_context = {})
  #     { label: 'Bookmarks with a tag', before: '{{linkding(tag=', after: ')}}', example: '{{linkding(tag=suppliers)}}' }
  #   end
  #
  # before / after: written around the cursor (or the selected text). Without after, before is the whole macro
  # example: shown beside the label (default: before + after)
  # fields: only offer it where it works: 'issue' (issue descriptions and notes, and their templates),
  #   'issue_template' (issue templates only) or 'wiki' (wiki pages only). Default: everywhere
  module WikiMacros
    FIELDS = %w[issue issue_template wiki].freeze

    module_function

    # For User.current; empty for share-link customers and other anonymous visitors
    def list
      return [] unless User.current.logged?

      (built_in + Redmine::Hook.call_hook(:qbo_wiki_macros, {}).flatten).filter_map { |entry| normalize(entry) }
    end

    def built_in
      [
        { label: I18n.t(:label_wiki_macro_estimate), before: '{{estimate(', after: ')}}', example: '{{estimate(1068)}}' },
        { label: I18n.t(:label_wiki_macro_invoice), before: '{{invoice(', after: ')}}', example: '{{invoice(1234)}}' },
        { label: I18n.t(:label_wiki_macro_issue_estimate), before: '{{estimate}}', fields: 'issue' },
        { label: I18n.t(:label_wiki_macro_issue_invoices), before: '{{invoice}}', fields: 'issue' },
        { label: I18n.t(:label_wiki_macro_issue_customer), before: '{{customer}}', fields: 'issue' },
        { label: I18n.t(:label_wiki_macro_estimate_notes), before: '{{estimate_notes}}', fields: 'issue_template' },
        { label: I18n.t(:label_wiki_macro_estimate_parts), before: '{{estimate_parts}}', fields: 'issue_template' },
        { label: I18n.t(:label_wiki_macro_doc_index), before: '{{qbo_doc_index}}', fields: 'wiki' },
        { label: I18n.t(:label_wiki_macro_doc), before: '{{qbo_doc(', after: ')}}', example: '{{qbo_doc(qbo/invoices)}}',
          fields: 'wiki' }
      ]
    end

    def normalize(entry)
      return unless entry.is_a?(Hash)

      entry = entry.symbolize_keys
      label, before, after = entry.values_at(:label, :before, :after).map(&:to_s)
      fields = entry[:fields].presence&.to_s
      return if label.blank? || before.blank? || (fields && FIELDS.exclude?(fields))

      { label: label, before: before, after: after, example: entry[:example].presence&.to_s || "#{before}#{after}",
        fields: fields }
    end
  end
end
