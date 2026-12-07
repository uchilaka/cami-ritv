# frozen_string_literal: true

require 'rails_helper'

# simple_form maps `:country` inputs to its PriorityInput, which delegates to
# the `country_select` form-builder method that the country_select gem adds.
# These examples pin that wiring so a gem or simple_form upgrade can't drop it.
RSpec.describe 'simple_form country inputs', type: :helper do
  let(:address_class) do
    Class.new do
      include ActiveModel::Model
      include ActiveModel::Attributes

      attribute :country, :string
      attribute :billing_country, :string

      def self.model_name
        ActiveModel::Name.new(self, nil, 'Address')
      end
    end
  end

  let(:address) { address_class.new(country: 'NG') }

  def render_input(attribute, **)
    helper.simple_form_for(address, url: '/addresses') do |f|
      f.input(attribute, **)
    end
  end

  def parse(html)
    Nokogiri::HTML.fragment(html)
  end

  it 'renders an explicit :country input as a select of ISO country codes' do
    select = parse(render_input(:country, as: :country)).at_css('select#address_country')

    expect(select).to be_present
    expect(select.css('option').map { |o| o['value'] }).to include('US', 'GB', 'NG')
  end

  it 'selects the current value' do
    select = parse(render_input(:country, as: :country)).at_css('select#address_country')

    expect(select.at_css('option[selected]')['value']).to eq('NG')
  end

  it 'infers a country select from an attribute name containing "country"' do
    select = parse(render_input(:billing_country)).at_css('select#address_billing_country')

    expect(select).to be_present
    expect(select.css('option').size).to be > 200
  end

  # country_select sorts the priority group by country name, so assert the set
  # rather than the order given.
  it 'puts priority countries first when given' do
    select = parse(render_input(:country, priority: %w[US NG])).at_css('select#address_country')

    expect(select.css('option').first(2).map { |o| o['value'] }).to contain_exactly('US', 'NG')
  end
end
