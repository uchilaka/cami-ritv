# frozen_string_literal: true

require 'rails_helper'
require 'lar_city/base_cmd'
require 'lib/commands/lar_city/cli/images_cmd'

RSpec.describe LarCity::BaseCmd do
  it { expect(described_class).to be < Thor }
  it { expect(described_class.exit_on_failure?).to be(true) }
  it { expect(described_class.class_options).to include(:verbose) }

  it 'is the superclass of the lx-cli commands' do
    expect(LarCity::CLI::ImagesCmd).to be < described_class
  end

  it 'no longer lives under LarCity::CLI' do
    expect(LarCity::CLI.const_defined?(:BaseCmd, false)).to be(false)
  end
end
