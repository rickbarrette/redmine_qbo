require File.expand_path('../test_helper', __dir__)

# Estimates, invoices and drafts offer other plugins a link to send (:view_send_to_links, e.g. redmine_chat's "Send to…")
class SendToLinksTest < Redmine::IntegrationTest
  include QboEditorTestHelper

  # Stands in for the plugin that sends them; draws nothing outside these tests
  class Listener < Redmine::Hook::ViewListener
    class << self
      attr_accessor :on
    end

    def view_send_to_links(context = {})
      return '' unless self.class.on

      tag.a('Send', class: 'test-send-to', href: context[:url], title: context[:title], rel: context[:permissions].join(' '))
    end
  end

  setup { Listener.on = true }
  teardown { Listener.on = false }

  def draft(document)
    QboDraft.create!(document: document, customer_id: 9101, user_id: 2, data: { customer_id: '9101' }.to_json)
  end

  def test_drafts_can_be_sent_from_the_list_and_the_editor
    estimate = draft('estimate')
    invoice = draft('invoice')
    name = Customer.find(9101).name
    login_with(:write_estimates, :write_invoices)
    get '/qbo_drafts'
    assert_response :success
    links = css_select('a.test-send-to').to_h { |a| [a['href'], [a['title'], a['rel']]] }
    assert_equal({ "/qbo_estimates/new?draft_id=#{estimate.id}" => ["Estimate draft – #{name}", 'write_estimates'],
                   "/qbo_invoices/new?draft_id=#{invoice.id}" => ["Invoice draft – #{name}", 'write_invoices'] }, links)
  end

  def test_the_estimate_and_invoice_pages_and_an_open_draft_have_it
    @fake.add(estimate_doc)
    estimate = draft('estimate')
    login_with(:write_estimates, :write_invoices)
    get '/qbo_estimates/598/edit'
    assert_response :success
    assert_select '.contextual .drdn-items a.test-send-to[href=?]', '/estimates/doc?id=598', 1
    get '/qbo_estimates/new', params: { draft_id: estimate.id }
    assert_select '.qbo-draft-notice a.test-send-to[href=?]', "/qbo_estimates/new?draft_id=#{estimate.id}", 1
  end

  def test_estimates_and_invoices_link_to_their_doc_address
    html = ApplicationController.renderer.render(
      inline: "<%= render 'qbo/send_to', document: 'estimate', id: 5, number: '1068', customer: 'Jane' %>" \
              "<%= render 'qbo/send_to', document: 'invoice', id: 6, number: '1234', customer: nil %>", layout: false
    )
    links = Nokogiri::HTML5.fragment(html).css('a.test-send-to')
    assert_equal ['/estimates/doc?id=5', '/invoices/doc?id=6'], links.map { |a| a['href'] }
    assert_equal ['Estimate #1068 – Jane', 'Invoice #1234'], links.map { |a| a['title'] }
    assert_includes links.first['rel'], 'update_source_notes'
    assert_includes links.last['rel'], 'view_payments'
  end
end
