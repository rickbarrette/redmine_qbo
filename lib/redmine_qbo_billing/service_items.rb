#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.


module RedmineQboBilling
  # The products/services that are work rather than parts (plugin setting "Services that aren't parts", e.g.
  # Alignment): left off the parts sheet, with no Ordered and Received boxes. Picked by hand, since QuickBooks' type
  # can't tell: it makes products added on the fly Services too. Labor (LaborItems) is never a part either.
  module ServiceItems
    module_function

    # The chosen products/services' QuickBooks ids; none until some are chosen
    def ids(settings = LaborItems.plugin_settings)
      Array(settings['service_item_ids']).map(&:to_s).reject(&:blank?).uniq
    end

    # What the settings page offers: everything that can go on a line but labor, and what's chosen already (e.g. made
    # inactive since)
    def choices
      Item.sellable.or(Item.where(id: ids)).where.not(id: LaborItems.item_ids).order(:name)
    end
  end
end
