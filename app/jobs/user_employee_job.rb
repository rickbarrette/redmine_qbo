#The MIT License (MIT)
#
#Copyright (c) 2016 - 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Keeps a Redmine user's QuickBooks employee in step with the user (with "Keep employees in step with users" on;
# queued by RedmineQbo::Patches::UserPatch and check_all):
# * link: a new user gets the employee of the same name (made active again if it was inactive), or a new one.
#   QuickBooks names are unique across customers, vendors and employees, so when a customer (or vendor) already
#   has the name, the new employee is named "First Last (Employee)" instead
# * deactivate / activate: locking a user makes its employee inactive, unlocking makes it active again
# * check: the user's employee is verified (it's in QuickBooks and has the user's name; if not, the user is
#   linked again as above), then made active or inactive to match the user
# Each step is safe to repeat, so a failed run is retried.
class UserEmployeeJob < ActiveJob::Base
  queue_as :default
  retry_on StandardError, wait: 5.minutes, attempts: 5

  # Time between the checks check_all queues: all at once, QuickBooks throttles them (429 ThrottleExceeded)
  CHECK_SPACING = 2.seconds

  # Checks every user against QuickBooks, e.g. when "Keep employees in step with users" is turned on: active
  # users and locked users with an employee, one every CHECK_SPACING. Returns how many have no employee yet
  # and how many are verified.
  def self.check_all
    unlinked = User.active.where(employee_id: nil).pluck(:id)
    linked = User.where(status: [User::STATUS_ACTIVE, User::STATUS_LOCKED]).where.not(employee_id: nil).pluck(:id)
    (unlinked + linked).each_with_index { |id, i| set(wait: i * CHECK_SPACING).perform_later(id, 'check') }
    { link: unlinked.size, verify: linked.size }
  end

  def perform(user_id, action)
    user = User.find_by(id: user_id)
    return unless user

    case action.to_s
    when 'link' then link(user)
    when 'deactivate' then set_active(user, false)
    when 'activate' then set_active(user, true)
    when 'check' then check(user)
    end
  end

  private

  def check(user)
    return unless user.active? || user.locked?

    relink(user) if user.employee_id.present? && !correct_employee?(user)
    link(user) if user.employee_id.blank?
    set_active(user, user.active?) if user.employee_id.present?
  end

  # The linked employee is in QuickBooks and has the user's name ("First Last", or its given and family names)
  def correct_employee?(user)
    remote = with_employees { |service| fetch_remote(service, user.employee_id) }
    return false unless remote

    wanted = self.class.comparable(self.class.display_name(user))
    names = [remote.display_name, [remote.given_name, remote.family_name].compact_blank.join(' ')]
    names.any? { |name| self.class.comparable(name) == wanted }
  end

  # The user's employee is someone else's (or gone): link the one with the user's name. A locked user only gets
  # an employee that's already in QuickBooks (it would be made inactive at once); otherwise the link is cleared.
  def relink(user)
    log "Employee ##{user.employee_id} of user ##{user.id} doesn't match the user; linking again"
    user.employee_id = nil
    linked = link(user, create: user.active?)
    user.update_column(:employee_id, nil) unless linked
  end

  # Links the user to the employee of the same name (made active if the user is), or a new one when create is
  # true. Returns the employee's id, or nil if none was linked.
  def link(user, create: true)
    return if user.employee_id.present?
    return unless user.active? || !create

    name = self.class.display_name(user)
    return if name.blank?

    remote = with_employees do |service|
      found = find_remote(service, name)
      if found
        log "Linking user ##{user.id} to existing employee ##{found.id}"
        user.active? ? activate_remote(service, found, true) : found
      elsif create
        log "Creating an employee for user ##{user.id}"
        create_remote(service, user, name)
      end
    end
    return unless remote

    EmployeeSyncService.new.sync_by_id(remote.id)
    user.update_column(:employee_id, remote.id)
    remote.id
  end

  def set_active(user, active)
    return if user.employee_id.blank?

    # Another active user still has this employee: leave it active
    if !active && User.active.where(employee_id: user.employee_id).where.not(id: user.id).exists?
      log "Employee ##{user.employee_id} of user ##{user.id} is still another active user's; leaving it active"
      return
    end

    log "Making employee ##{user.employee_id} of user ##{user.id} #{active ? 'active' : 'inactive'}"
    with_employees do |service|
      remote = fetch_remote(service, user.employee_id)
      activate_remote(service, remote, active) if remote
    end
    EmployeeSyncService.new.sync_by_id(user.employee_id)
  end

  # The employee, or nil if QuickBooks has none with that id (other errors are raised, so the job retries)
  def fetch_remote(service, id)
    remote = service.fetch_by_id(id)
    remote&.id.present? ? remote : nil
  rescue Quickbooks::IntuitRequestException => e
    raise unless e.message.to_s.match?(/not found/i) || e.try(:code).to_s == '610'

    nil
  end

  # The employee named name, or "name (Employee)" (see create_remote)
  def find_remote(service, name)
    [name, self.class.employee_name(name)].each do |candidate|
      remote = find_remote_named(service, candidate)
      return remote if remote
    end
    nil
  end

  def find_remote_named(service, name)
    local = Employee.find_by(name: name)
    remote = local && fetch_remote(service, local.id)
    return remote if remote

    escaped = name.gsub('\\') { '\\\\' }.gsub("'") { "\\'" }
    service.query("SELECT * FROM Employee WHERE DisplayName = '#{escaped}' AND Active IN (true, false)").entries.first
  end

  # QuickBooks names are unique across customers, vendors and employees, inactive ones included: when a
  # customer or vendor already has the user's name, the employee is named "name (Employee)". Its given and
  # family names stay the user's, so check still knows it's theirs.
  def create_remote(service, user, name)
    service.create(build_remote(user, name))
  rescue Quickbooks::IntuitRequestException => e
    raise unless duplicate_name?(e)

    log "#{name} is already a QuickBooks name; naming user ##{user.id}'s employee #{self.class.employee_name(name)}"
    service.create(build_remote(user, self.class.employee_name(name)))
  end

  def duplicate_name?(error)
    error.try(:code).to_s == '6240' || error.message.to_s.match?(/duplicate name/i)
  end

  def activate_remote(service, remote, active)
    return remote if remote.active? == active

    remote.active = active
    service.update(remote)
  end

  def build_remote(user, name)
    remote = Quickbooks::Model::Employee.new
    remote.given_name = self.class.clean(user.firstname)
    remote.family_name = self.class.clean(user.lastname)
    remote.display_name = name
    # QuickBooks refuses an address without @ and a dot; the employee is made without one then
    remote.primary_email_address = Quickbooks::Model::EmailAddress.new(user.mail) if self.class.valid_email?(user.mail)
    remote.active = true
    remote
  end

  # The user's first and last name; QuickBooks refuses colons in names
  def self.display_name(user)
    clean([user.firstname, user.lastname].compact_blank.join(' '))
  end

  def self.employee_name(name)
    "#{name} (Employee)"
  end

  def self.valid_email?(mail)
    mail.to_s.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)
  end

  def self.comparable(name)
    clean(name)&.downcase
  end

  def self.clean(value)
    value.to_s.delete(':').squish.presence
  end

  def with_employees(&block)
    QboConnectionService.with_qbo_service(entity: 'Employee', &block)
  end

  def log(msg)
    Rails.logger.info "[UserEmployeeJob] #{msg}"
  end
end
