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
  module Patches
    module UserPatch
      extend ActiveSupport::Concern

      prepended do
        belongs_to :employee, primary_key: :id

        # With "Keep employees in step with users" on (see RedmineQbo.employee_user_sync?): a new active user
        # gets a QuickBooks employee, and locking or unlocking a user makes its employee inactive or active
        after_commit :sync_qbo_employee, on: [:create, :update]
      end

      private

      def sync_qbo_employee
        return if anonymous? || !RedmineQbo.employee_user_sync?

        created = previously_new_record?
        return unless created || saved_change_to_status?

        action =
          if locked?
            'deactivate' if !created && employee_id.present?
          elsif active?
            # Created active, or activated after registering: a new employee. Unlocked: its employee again.
            if created || status_before_last_save == User::STATUS_REGISTERED
              'link' if employee_id.blank?
            elsif employee_id.present?
              'activate'
            end
          end
        UserEmployeeJob.perform_later(id, action) if action
      rescue StandardError => e
        Rails.logger.error "[UserPatch] Could not queue the QuickBooks employee job for user ##{id}: #{e.message}"
      end
    end
  end
end
