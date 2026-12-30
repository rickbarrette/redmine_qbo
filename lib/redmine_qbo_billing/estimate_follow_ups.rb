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
  # Estimates the sales team should follow up: coming up on 30 days old and still pending in QuickBooks (not
  # accepted, rejected, converted or closed). Worked out from the synced estimates, so one drops off the lists by
  # itself once its status changes. Off until it's turned on in the plugin settings.
  module EstimateFollowUps
    DEFAULT_FROM_DAYS = 25
    DEFAULT_UNTIL_DAYS = 60

    module_function

    def enabled?
      settings['follow_up_estimates'].to_s == '1'
    end

    # True when the user gets the lists: they're on, and the user may write estimates
    def visible?(user = User.current)
      enabled? && RedmineQboBilling.writer?(user)
    end

    # The age, in days, estimates are flagged at
    def from_days
      days('follow_up_from_days', DEFAULT_FROM_DAYS)
    end

    # The age, in days, they're given up on, so years of old pending estimates aren't listed
    def until_days
      [days('follow_up_until_days', DEFAULT_UNTIL_DAYS), from_days].max
    end

    # The flagged estimates, oldest first (none while it's off)
    def estimates(today: User.current.today)
      return Estimate.none unless enabled?

      Estimate.where(follow_up: true, txn_status: [nil, *EstimateWriter::ACCEPTABLE_STATUSES], txn_date: dates(today))
              .order(:txn_date, :id)
    end

    # The ones the user wrote: the sales person is the name of whoever wrote the estimate in Redmine
    def written_by(user, today: user.today)
      estimates(today: today).where(sales_person: user.name)
    end

    # The same check for one estimate already loaded, e.g. in a customer's list
    def flagged?(estimate, today: User.current.today)
      enabled? && estimate.follow_up? && estimate.txn_date.present? && dates(today).cover?(estimate.txn_date) &&
        EstimateWriter::ACCEPTABLE_STATUSES.include?(estimate[:txn_status].to_s)
    end

    # Never list this estimate (by its QuickBooks id): for plugins that make estimates of work already agreed to, e.g.
    # redmine_qbo_lineitems billing a work order's line items. Syncing it again keeps this.
    def skip(estimate_id)
      return if set(estimate_id, false)

      Rails.logger.warn "[RedmineQboBilling] Estimate #{estimate_id} isn't synced yet: it may be listed to follow up"
    end

    # Turns follow-ups on or off for an estimate; false when it isn't synced. Turned on, it's listed again once it's
    # the right age and still pending.
    def set(estimate_id, follow_up)
      estimate = Estimate.where(id: estimate_id)
      estimate.exists? && estimate.update_all(follow_up: follow_up) && true
    end

    # Whether the user is offered the switch for this estimate: only a pending one is ever followed up
    def switchable?(estimate, user = User.current)
      estimate.present? && visible?(user) && EstimateWriter::ACCEPTABLE_STATUSES.include?(estimate[:txn_status].to_s)
    end

    def dates(today)
      (today - until_days)..(today - from_days)
    end

    def days(key, default)
      value = settings[key].to_s.strip
      value.match?(/\A\d+\z/) ? value.to_i : default
    end

    def settings
      Setting.plugin_redmine_qbo || {}
    end
  end
end
