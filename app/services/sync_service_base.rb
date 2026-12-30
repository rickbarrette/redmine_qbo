#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

class SyncServiceBase
  # QuickBooks ends a request after 45 seconds; a page of 1000 transactions with their lines can run close to that
  PAGE_SIZE = 500

  # Subclasses should initialize with a QBO client instance
  def initialize()
    @entity = self.class.model_class
    @page_size = self.class.page_size 
  end

  # Subclasses can implement this to overide the default page size
  def self.page_size
    @page_size = PAGE_SIZE
  end

  # Subclasses must implement this to specify which local model they sync (e.g. Customer, Invoice)
  def self.model_class
    raise NotImplementedError
  end

  # Subclasses return true to remove, after a full sync, the local records QuickBooks no longer has: ones
  # deleted there while its webhook was missed
  def self.prune_on_full_sync?
    false
  end

  # Sync all entities, or only those updated since the last sync
  def sync(full_sync: false)
    log "Starting #{full_sync ? 'full' : 'incremental'} #{@entity.name} sync with page size of: #{@page_size}"
    started = Time.current
    seen = Set.new
    @failures = 0
    QboConnectionService.with_qbo_service(entity: @entity) do |service|
      query = build_query(full_sync)  
      service.query_in_batches(query, per_page: @page_size) do |batch|
        entries = Array(batch)
        log "Processing batch of #{entries.size} #{@entity.name}"
        entries.each do |remote|
          seen << remote.id.to_i
          persist(remote)
        end
        QboSyncStatus.progress(@entity.name, entries.size)
      end
    end

    prune_missing(seen, started) if full_sync && self.class.prune_on_full_sync?
    if @failures.zero?
      QboSyncMark.completed(@entity.name, started)
      log "#{@entity.name} sync complete"
    else
      Rails.logger.error "[#{@entity.name}SyncService] #{@failures} #{@entity.name} records couldn't be saved; the next sync reads them again"
    end
  end

  # Sync a single entity by its QBO ID (webhook usage)
  def sync_by_id(id)
    log "Syncing #{@entity.name} with ID #{id}"
    QboConnectionService.with_qbo_service(entity: @entity) do |service|
      remote = service.fetch_by_id(id)
      persist(remote)
      after_sync_by_id(remote) if remote
    end
  end

  private

  def attach_documents(local, remote)
    # Override in subclasses if the entity has attachments (e.g. Invoice)
  end

  # Override in subclasses to follow up a single-record sync (a webhook, or a save in Redmine), e.g. a payment
  # refreshing its customer's balance. Full and incremental syncs skip it: they sync the customers themselves.
  def after_sync_by_id(remote)
  end

  # Refreshes the remote's customer (its balance changed with this payment or invoice)
  def sync_customer_of(remote)
    id = remote.customer_ref&.value
    CustomerSyncService.new.sync_by_id(id) if id.present?
  rescue StandardError => e
    log "Could not refresh customer #{id}: #{e.message}"
  end

  # Builds a QBO query for retrieving entities
  def build_query(full_sync)
    if full_sync
      "SELECT * FROM #{@entity.name} ORDER BY Id"
    else
      # Before the first sync that kept a mark: the newest local record, as it was
      last_update = QboSyncMark.synced_to(@entity.name) || @entity.maximum(:updated_at) || 1.year.ago

      <<~SQL.squish
        SELECT * FROM #{@entity.name}
        WHERE MetaData.LastUpdatedTime > '#{last_update.utc.iso8601}'
        ORDER BY MetaData.LastUpdatedTime
      SQL
    end
  end

  # Determine if a remote entity should be deleted locally (e.g. if it's marked inactive in QBO)
  def destroy_local?(remote)
    false
  end

  # Attribute Mapping DSL
  #
  # This DSL defines how attributes from a QuickBooks Online (QBO) entity
  # are mapped onto a local ActiveRecord model during synchronization.
  #
  # Each mapping registers a lambda in `attribute_map`. When a remote QBO
  # object is processed, the lambda is executed to extract and transform
  # the value that will be assigned to the local model attribute.
  #
  # The DSL supports several mapping patterns:
  #
  # 1. Direct attribute mapping (same name)
  #
  #      map_attribute :doc_number
  #
  #    Equivalent to:
  #
  #      local.doc_number = remote.doc_number
  #
  # 2. Renamed attribute mapping
  #
  #      map_attribute :total_amount, :total
  #
  #    Equivalent to:
  #
  #      local.total_amount = remote.total
  #
  # 3. Custom transformation logic
  #
  #      map_attribute :qbo_updated_at do |remote|
  #        remote.meta_data&.last_updated_time
  #      end
  #
  #    Useful for nested fields or computed values.
  #
  # 4. Bulk attribute mapping
  #
  #      map_attributes :doc_number, :txn_date, :due_date
  #
  #    Convenience helper that maps multiple attributes with identical names.
  #
  # 5. Foreign key / reference mapping
  #
  #      map_belongs_to :customer
  #
  #    Resolves a QBO reference object (e.g. `customer_ref.value`) and finds
  #    the associated local ActiveRecord model.
  #
  # 6. Specialized helpers
  #
  #      map_phone :phone_number, :primary_phone
  #
  #    Extracts and normalizes phone numbers by stripping non-digit characters.
  #
  # Internally, the mappings are stored in `attribute_map` and executed by the
  # SyncService during `process_attributes`, which iterates through each mapping
  # and assigns the computed value to the local record.
  #
  # This design keeps synchronization services declarative, readable, and easy
  # to extend while centralizing transformation logic in a single DSL.
  class << self

    def map_attributes(*attrs)
      attrs.each do |attr|
        map_attribute(attr)
      end
    end

    def map_attribute(local_attr, remote_attr = nil, &block)
      attribute_map[local_attr] =
        if block_given?
          block
        elsif remote_attr
          ->(remote) do
            remote_attr.to_s.split('.').reduce(remote) do |obj, method|
              obj&.public_send(method)
            end
          end
        else
          ->(remote) { remote.public_send(local_attr) }
        end
    end

    def attribute_map
      @attribute_map ||= {}
    end

    def map_belongs_to(local_attr, ref: nil, model: nil)
      ref ||= "#{local_attr}_ref"
      model ||= local_attr.to_s.classify.constantize

      attribute_map[local_attr] = lambda do |remote|
        ref_obj = remote.public_send(ref)
        id = ref_obj&.value
        id ? model.find_by(id: id) : nil
      end
    end

    def map_phone(local_attr, remote_attr)
      attribute_map[local_attr] = lambda do |remote|
        phone = remote.public_send(remote_attr)
        phone&.free_form_number&.gsub(/\D/, '')
      end
    end
  end
  
  # Deletes the local records a completed full sync didn't see. A sync that failed part way raised before
  # this, and one that saw nothing deletes nothing. Records saved since the sync started (a webhook, or a save
  # in Redmine, while it ran) stay: QuickBooks may have created them after the sync read past their ids.
  def prune_missing(seen, started)
    return if seen.empty?

    candidates = @entity.where(updated_at: ...started).or(@entity.where(updated_at: nil)).pluck(:id)
    missing = candidates.reject { |id| seen.include?(id) }
    missing = confirm_missing(missing)
    return if missing.empty?

    missing.each_slice(500) { |ids| @entity.remove_deleted_in_qbo(ids) }
    log "Deleted #{missing.size} #{@entity.name} no longer in QuickBooks: #{missing.join(', ')}"
  end

  # The ids QuickBooks really doesn't have, asking for them by id: one missed between two pages of the sync (records
  # deleted meanwhile shift the pages) isn't gone
  def confirm_missing(ids)
    ids.each_slice(100).flat_map do |slice|
      found = QboConnectionService.with_qbo_service(entity: @entity) do |service|
        list = slice.map { |id| "'#{id.to_i}'" }.join(', ')
        service.query("SELECT * FROM #{@entity.name} WHERE Id IN (#{list})", per_page: 100).entries.map { |remote| remote.id.to_i }
      end
      slice - found
    end
  end

  # A record that couldn't be saved
  def failed(remote, error)
    @failures = @failures.to_i + 1
    Rails.logger.error "[#{@entity.name}SyncService] Failed to sync #{@entity.name} #{remote.id}: #{error.class}: #{error.message}"
  end

  # Log messages with the entity type for better traceability
  def log(msg)
    Rails.logger.info "[#{@entity.name}SyncService] #{msg}"
  end

  # Create or update a local entity record based on the QBO remote data. If another sync inserts the same
  # record at the same moment (e.g. a save in Redmine and QuickBooks' webhook), the database's unique id
  # refuses the second insert; it's then retried once as an update of the row the other sync created.
  def persist(remote, retried: false)
    local = @entity.find_or_initialize_by(id: remote.id)
    
    if destroy_local?(remote)
      if local.persisted?
        local.destroy
        log "Deleted #{@entity.name} #{remote.id}"
      end
      return
    end

    process_attributes(local, remote)
    
    if local.new_record? || local.changed?
      was_new = local.new_record?
      local.skip_qbo_push = true
      local.save!
      log "#{was_new ? 'Created' : 'Updated'} #{@entity.name} #{remote.id}"
      attach_documents(local, remote)
    end

  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid => e
    if !retried && (e.is_a?(ActiveRecord::RecordNotUnique) || @entity.exists?(id: remote.id))
      log "#{@entity.name} #{remote.id} was saved by another sync meanwhile; updating it instead"
      return persist(remote, retried: true)
    end
    failed(remote, e)
  rescue => e
    failed(remote, e)
  end

  # Maps remote attributes to local model
  def process_attributes(local, remote)
    log "Processing #{@entity} ##{remote.id}"
    # Set before the setters run, so a model's setters that also write its QuickBooks details (e.g.
    # Customer#email=) leave them alone: the values come from QuickBooks
    local.skip_qbo_push = true

    self.class.attribute_map.each do |local_attr, mapper|
      value = mapper.call(remote)
      # A stored column is compared as stored (a model's reader may fall back to QuickBooks while it's empty)
      current = local.has_attribute?(local_attr) ? local[local_attr] : local.public_send(local_attr)

      if current != value
        local.public_send("#{local_attr}=", value)
      end
    end
  end
end