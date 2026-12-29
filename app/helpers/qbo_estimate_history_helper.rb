#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Words for an estimate's sourcing history (QboEstimateJournal)
module QboEstimateHistoryHelper
  # A detail as a sentence, e.g. "#2 Lift Kit: Source changed from Vendor A to Vendor B"
  def sourcing_history_detail(detail)
    property = detail['property']
    key =
      case property
      when 'note'
        if detail['old'].nil? then :text_sourcing_note_set
        else detail['new'].nil? ? :text_sourcing_note_deleted : :text_sourcing_note_changed
        end
      when 'removed'
        detail['old'] || detail['status'] ? :text_sourcing_removed_was : :text_sourcing_removed
      else
        detail['new'] ? :"text_sourcing_#{property}" : :"text_sourcing_#{property}_cleared"
      end
    was = [(l(:"label_parts_#{detail['status']}") if detail['status']), (tag.i(detail['old']) if detail['old'])].compact
    # The line's number then; the first entries were saved without one
    name = [("##{detail['number']}" if detail['number']), detail['line'].presence || l(:label_sourcing_history_line)].compact.join(' ')
    # Everything put into the sentence is escaped (tag, safe_join)
    l(key, line: tag.strong(name),
           old: tag.i(detail['old']), new: tag.i(detail['new']), was: safe_join(was, ', ')).html_safe
  end
end
