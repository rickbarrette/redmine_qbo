#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Up to when a type of QuickBooks record (Invoice, Customer...) has been read without failures: Sync changes asks
# QuickBooks for what changed since. The local records' own updated_at can't tell: a webhook or a save in Redmine
# updates one record while others changed earlier are still missing.
class QboSyncMark < ApplicationRecord
  # QuickBooks' clock and ours may differ a little; reading a few records twice does no harm
  OVERLAP = 5.minutes

  def self.synced_to(entity)
    where(entity: entity.to_s).pick(:synced_to)
  end

  # A sync started at that time has read everything
  def self.completed(entity, started)
    mark = find_or_initialize_by(entity: entity.to_s)
    mark.update!(synced_to: started - OVERLAP)
  rescue ActiveRecord::RecordNotUnique
    retry
  end
end
