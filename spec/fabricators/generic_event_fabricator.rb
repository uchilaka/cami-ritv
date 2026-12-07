# frozen_string_literal: true

# == Schema Information
#
# Table name: generic_events
#
#  id             :uuid             not null, primary key
#  eventable_type :string
#  slug           :string
#  status         :string
#  type           :string           not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  eventable_id   :uuid
#
# Indexes
#
#  index_generic_events_on_eventable  (eventable_type,eventable_id)
#  index_generic_events_on_slug       (slug) UNIQUE
#
Fabricator(:generic_event) do
  transient :integration
end

Fabricator(:deal_created_event, from: :generic_event) do
  status { 'pending' }

  type do |attrs|
    if attrs[:integration] == :notion
      'Notion::DealCreatedEvent'
    else
      'Generic::DealCreatedEvent'
    end
  end

  integration do |attrs|
    if attrs[:integration].present?
      attrs[:integration]
    elsif /^Notion::/.match?(attrs[:type])
      :notion
    end
  end

  metadatum do |attrs|
    if attrs[:integration] == :notion
      Fabricate(:notion_webhook_event_metadatum, variant: :deal_created)
    else
      Fabricate(:metadatum)
    end
  end
end

Fabricator(:deal_updated_event, from: :generic_event) do
  status { 'pending' }

  type do |attrs|
    if attrs[:integration] == :notion
      'Notion::DealUpdatedEvent'
    else
      'Generic::DealUpdatedEvent'
    end
  end

  integration do |attrs|
    if attrs[:integration].present?
      attrs[:integration]
    elsif /^Notion::/.match?(attrs[:type])
      :notion
    end
  end

  metadatum do |attrs|
    if attrs[:integration] == :notion
      Fabricate(:notion_webhook_event_metadatum, variant: :deal_updated)
    else
      Fabricate(:metadatum)
    end
  end
end

%i[vendor_created vendor_updated].each do |variant|
  Fabricator(:"#{variant}_event", from: :generic_event) do
    status { 'pending' }
    type "Notion::#{variant.to_s.camelize}Event"
    metadatum { Fabricate(:notion_webhook_event_metadatum, variant:) }
  end
end
