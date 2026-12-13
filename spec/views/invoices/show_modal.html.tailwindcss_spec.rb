# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'invoices/show_modal', type: :view do
  let(:invoiceable) { Fabricate :account }
  let(:invoice) do
    Fabricate(
      :invoice,
      invoiceable:,
      invoice_number: 'INV-04',
      amount: '9.99',
      due_amount: '7.99',
      status: 'partially_paid'
    )
  end
  before(:each) do
    assign(:invoice, invoice)
  end

  it 'renders the invoice title in the modal header' do
    render
    assert_select '[data-modal-section="header"] h3', text: 'Invoice #INV-04', count: 1
    assert_select '[data-modal-section="header"] #invoice-status', text: 'PARTIALLY_PAID', count: 1
  end

  it 'no longer renders the title in the modal body' do
    render
    assert_select '[data-modal-section="body"] h1', count: 0
    assert_select '#invoice-status', count: 1
  end

  it 'renders a close button that dismisses the modal through Turbo' do
    render
    assert_select "[data-modal-section='header'] form.hide-modal-action[action='#{invoices_path}']" do
      assert_select 'button[type=submit][data-modal-turbo-hide]', count: 1
      assert_select 'button .sr-only', text: 'Close modal'
    end
    assert_select 'form.hide-modal-action[data-turbo=false]', count: 0
  end
end
