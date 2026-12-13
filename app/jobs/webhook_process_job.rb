#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

class WebhookProcessJob < ActiveJob::Base
  queue_as :default
  retry_on StandardError, wait: 5.minutes, attempts: 5

  ALLOWED_ENTITIES = %w[
    Customer
    Invoice
    Estimate
    Employee
    Payment
  ].freeze

  # Process incoming QBO webhook notifications and sync relevant data to Redmine
  def perform(raw_body)
    log "Received webhook: #{raw_body}"
    data = JSON.parse(raw_body)
    realm_id = Qbo.first&.realm_id.to_s

    data.fetch('eventNotifications', []).each do |notification|
      # Only events for the company this Redmine is connected to. Another company's ids would
      # match unrelated records here, and its deletes would remove them.
      unless realm_id.present? && notification['realmId'].to_s == realm_id
        log "Skipped events for company #{notification['realmId'].inspect}: connected to #{realm_id.presence || 'none'}"
        next
      end
      entities = notification.dig('dataChangeEvent', 'entities') || []

      entities.each do |entity|
        process_entity(entity)
      end
    end

    Qbo.update_time_stamp
  end

  private

  # Process a single entity from the webhook payload and sync it to Redmine if it's an allowed type
  def process_entity(entity)
    log "Processing entity: #{entity}"
    name = entity['name']
    id   = entity['id']&.to_i

    entities = ALLOWED_ENTITIES.dup
    # Allow other plugins to add addtional qbo entities via Hooks
    Redmine::Hook.call_hook( :qbo_additional_entities ).each do |context|
        next unless context
        Array(context).each do |entity|
          entities.push(entity)
          log "Added additional QBO entity #{entity}"
        end
    end
    return unless entities.include?(name)

    model = name.safe_constantize
    return unless model

    if entity['deletedId']
      remove_deleted(model, entity['deletedId'])
      return
    end

    if entity['operation'] == "Delete"
      remove_deleted(model, id)
    else
      model.sync_by_id(id)
    end
  rescue => e
    log "#{e.message}"
  end

  # Removes the local record, with whatever points at it (QboBaseModel.remove_deleted_in_qbo)
  def remove_deleted(model, id)
    model.respond_to?(:remove_deleted_in_qbo) ? model.remove_deleted_in_qbo(id) : model.delete(id)
  end

  def log(msg)
    Rails.logger.info "[WebhookProcessJob] #{msg}"
  end
end