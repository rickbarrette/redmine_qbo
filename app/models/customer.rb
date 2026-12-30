#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

class Customer < QboBaseModel

  include Redmine::Acts::Searchable
  include Redmine::Acts::Event  

  has_many :issues
  has_many :invoices
  has_many :estimates
  has_many :payments
  validates_presence_of :name
  validates :id, uniqueness: true, allow_nil: true
  before_validation :normalize_phone_numbers
  self.primary_key = :id
  qbo_sync push: true, label: :label_customers, list_path: :customers_path, sync_path: :sync_customers_path,
           position: 10

  # Normalize the local database column :name (capitalize each word, keep acronyms like LLC as typed)
  normalizes :name, with: ->(name) { RedmineQbo::TitleCase.call(name.to_s.strip) }
  
  acts_as_searchable columns: %w[name phone_number mobile_phone_number ],
                     scope: ->(_context) { left_joins(:project) },
                     date_column: :updated_at

  acts_as_event :title => Proc.new {|o| "#{o}"},
                :url => Proc.new {|o| { :controller => 'customers', :action => 'show', :id => o.id} },
                :type => :to_s,
                :description => Proc.new {|o| "#{I18n.t :label_primary_phone}: #{format_phone(o.phone_number)} #{I18n.t:label_mobile_phone}: #{format_phone(o.mobile_phone_number)}"},
                :datetime => Proc.new {|o| o.updated_at || o.created_at}

  # Contact details are kept by the customer sync (email, billing and shipping address, notes), so pages,
  # reminders and search don't ask QuickBooks. nil until the customer next syncs: read from QuickBooks then.
  # Saving in Redmine writes both the column and the QuickBooks details pushed after the save; while a sync
  # applies QuickBooks' values (skip_qbo_push), only the column changes.

  # A phone number as shown: (401) 555-0100 for 10 digits (or 11 starting with 1), 555-0100 for 7, else as it is
  # (an extension, a number from abroad). Numbers are kept as digits only (normalize_phone_numbers); QuickBooks
  # has them as typed.
  def self.format_phone(number)
    digits = number.to_s.gsub(/\D/, '')
    digits = digits[1..] if digits.length == 11 && digits.start_with?('1')
    case digits.length
    when 10 then "(#{digits[0, 3]}) #{digits[3, 3]}-#{digits[6, 4]}"
    when 7 then "#{digits[0, 3]}-#{digits[3, 4]}"
    else number.to_s
    end
  end

  # The customer's email address(es), as QuickBooks has them (may be several, comma separated)
  def email
    self[:email].nil? ? details&.email_address&.address : self[:email]
  end

  def email=(s)
    self[:email] = s.to_s
    details.email_address = s unless skip_qbo_push
  end

  # The billing address as printed ("123 Main St\nSpringfield, RI 02900"), or ""
  def billing_address_text
    self[:billing_address].nil? ? RedmineQboBilling::EstimateWriter.format_address(details&.billing_address) : self[:billing_address]
  end

  # The shipping address as printed, or ""
  def shipping_address_text
    self[:shipping_address].nil? ? RedmineQboBilling::EstimateWriter.format_address(details&.shipping_address) : self[:shipping_address]
  end

  def notes
    self[:notes].nil? ? details&.notes : self[:notes]
  end

  # Customers are not bound by a project
  # but we need to implement this method for the Redmine::Acts::Searchable interface
  def project
    nil
  end

  # The customer's mobile phone, as shown (see format_phone)
  def mobile_phone
    number = details&.mobile_phone&.free_form_number
    number && self.class.format_phone(number)
  end
  
  # Updates the customer's mobile phone number, here and in QuickBooks
  def mobile_phone=(n)
    self.mobile_phone_number = n.presence
    pn = Quickbooks::Model::TelephoneNumber.new
    pn.free_form_number = n
    details.mobile_phone = pn
  end

  # Updates Both local DB name & QBO display_name
  def name=(s)
    super(s)
    # Write the normalized value from Active Record to QBO details (not while a sync applies QuickBooks' name)
    details.display_name = self.name unless skip_qbo_push
  end

  # Normalizes phone numbers by removing non-digit characters. This method is called before validation to ensure that phone numbers are stored in a consistent format, which can help with searching and integration with external systems like QuickBooks Online.
  def normalize_phone_numbers
    self.phone_number = phone_number.to_s.gsub(/\D/, '') if phone_number.present?
    self.mobile_phone_number = mobile_phone_number.to_s.gsub(/\D/, '') if mobile_phone_number.present?
  end

  # Sets the notes for the customer
  def notes=(s)
    self[:notes] = s.to_s
    details.notes = s unless skip_qbo_push
  end

  # The customer's primary phone, as shown (see format_phone); other plugins' pages show this (e.g. the appointment page)
  def primary_phone
    number = details&.primary_phone&.free_form_number
    number && self.class.format_phone(number)
  end
  
  # Updates the customer's primary phone number, here (the list, the page, search) and in QuickBooks
  def primary_phone=(n)
    self.phone_number = n.presence
    pn = Quickbooks::Model::TelephoneNumber.new
    pn.free_form_number = n
    details.primary_phone = pn
  end

  # Seach for customers by name, phone number, email or billing address (Redmine's search)
  def self.search(search)
    #return none if search.blank?
    like = "%#{sanitize_sql_like(search)}%"
    where("name LIKE :s OR phone_number LIKE :s OR mobile_phone_number LIKE :s OR email LIKE :s OR billing_address LIKE :s",
          s: like)
  end

  # Override the defult redmine seach method to rank results by id
  def self.search_result_ranks_and_ids(tokens, user, project = nil, options = {})
    return {} if tokens.blank?
    # Redmine's search doesn't check permissions for a registered type
    return {} unless (user || User.current).allowed_to?(:view_customers, nil, global: true)


    scope = self.all

    tokens.each do |token|
      scope = scope.search(token)
    end

    ids = scope.distinct.limit(options[:limit] || 100).pluck(:id)
    ids.index_with { |id| id }
  end
  
  # returns a human readable string
  def to_s
    last4 = phone_number&.last(4)
    last4.present? ? "#{name} - #{last4}" : name.to_s
  end
  
end