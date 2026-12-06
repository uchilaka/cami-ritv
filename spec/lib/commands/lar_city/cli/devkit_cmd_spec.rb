# frozen_string_literal: true

require 'rails_helper'
require 'commands/lar_city/cli/devkit_cmd'

RSpec.describe LarCity::CLI::DevkitCmd, type: :command do
  let(:command) { described_class.new([], **command_opts) }
  let(:command_opts) { {} }
  let(:stdout) { StringIO.new }
  let(:stderr) { StringIO.new }

  describe '#force?' do
    subject(:force?) { command.send(:force?) }

    context 'when --force option is true' do
      let(:command_opts) { { force: true } }

      it { expect(force?).to be true }
    end

    context 'when --force option is false' do
      let(:command_opts) { { force: false } }

      it { expect(force?).to be false }
    end

    context 'when --force option is not provided' do
      let(:command_opts) { {} }

      it { expect(force?).to be false }
    end
  end

  describe '#setup_webhooks' do
    subject(:run_command) { command.invoke(:setup_webhooks, [], **command_opts) }

    let(:command_opts) { { verbose: true, vendor: vendor_slug.to_s } }
    let(:stub_vendor_creds) { nil }
    let(:vendor_slug) { nil }

    context 'in test environment' do
      let(:command_opts) { { vendor: 'notion' } }

      around do |example|
        with_modified_env(RAILS_ENV: 'test') { example.run }
      end

      it { expect { run_command }.to output(%r{🚫 Skipping webhook setup in test environment}).to_stdout }
    end

    context 'in non-test environment' do
      before do
        allow(Rails.application.credentials).to receive(vendor_slug) { stub_vendor_creds }
      end

      around do |example|
        with_modified_env(RAILS_ENV: 'development') { example.run }
      end

      context 'when vendor is supported' do
        let(:stub_vendor_creds) { ActiveSupport::OrderedOptions.new }
        let(:webhook) { Webhook.find_by(slug: vendor_slug) }

        context 'and vendor is "notion"' do
          let(:vendor_slug) { :notion }
          let(:deal_database_id) { 'test-notion-deal-db-id' }
          let(:integration_id) { 'notion-int-id' }
          let(:mock_notion_creds) do
            { deal_database_id:, integration_id:, verification_token:, vendor_database_id: }
          end
          let(:vendor_database_id) { 'test-notion-db-id' }
          let(:verification_token) { 'test-notion-verification-token' }

          before do
            mock_notion_creds.each_pair do |key, value|
              stub_vendor_creds[key] = value
            end
          end

          context 'and the webhook does not exist' do
            it 'creates a new webhook' do
              expect { run_command }.to change(Webhook, :count).by(1).and \
                output(%r{⚡ Webhook for notion has been set up successfully}).to_stdout
            end

            context 'after creating the webhook' do
              before { run_command }

              it 'updates the expected webhook data' do
                mock_notion_creds.each_pair do |key, value|
                  next if %w[verification_token].include?(key.to_s)

                  expect(webhook.data[key.to_s]).to eq(value)
                end
              end

              it { expect(webhook.verification_token).to eq(verification_token) }

              it 'sets :records_index_workflow_name to the expected value' do
                expect(webhook.records_index_workflow_name).to eq(Notion::Deals::DownloadLatestWorkflow.name.to_s)
              end

              it 'sets :record_download_workflow_name to the expected value' do
                expect(webhook.record_download_workflow_name).to eq(Notion::Deals::DownloadWorkflow.name.to_s)
              end
            end
          end

          context 'when webhook exists' do
            let!(:webhook) { Fabricate(:webhook, integration: :notion, verification_token:, status: :active) }

            it { expect { run_command }.not_to(change(Webhook, :count)) }
            it { expect { run_command }.to change { webhook.reload.data['deal_database_id'] }.to(deal_database_id) }
            it { expect { run_command }.to change { webhook.reload.data['vendor_database_id'] }.to(vendor_database_id) }

            it do
              expect { run_command }.to \
                change { webhook.reload.data['records_index_workflow_name'] }
                  .to(Notion::Deals::DownloadLatestWorkflow.name.to_s)
            end

            it do
              expect { run_command }.to \
                change { webhook.reload.data['record_download_workflow_name'] }
                  .to(Notion::Deals::DownloadWorkflow.name.to_s)
            end

            # TODO: still sloppy codegen - verify all fields are updated as expected
            xit 'reports no changes if the webhook is up to date' do
              webhook.set_on_data(integration_id: 'notion-int-id', deal_database_id: 'deal-db-id')
              webhook.save!
              command.invoke(:setup_webhooks, [], { vendor: 'notion' })
              expect(stdout.string).to include('💅🏾 Webhook for notion is already up to date.')
            end

            # TODO: still sloppy codegen - verify all fields are updated as expected
            xit 'forces an upsert with the --force option' do
              command.invoke(:setup_webhooks, [], { vendor: 'notion', force: true })
              expect(stdout.string).to include('⚡ Webhook for notion has been set up successfully.')
              expect(webhook.reload.data['integration_id']).to eq('notion-int-id')
            end
          end
        end

        context 'with vendor "zoho"', skip: 'TODO: validate possibly sloppy codegen' do
          it 'raises NotImplementedError' do
            expect { command.invoke(:setup_webhooks, [], { vendor: 'zoho' }) }.to raise_error(NotImplementedError)
          end
        end
      end

      context 'with an unsupported vendor', skip: 'TODO: validate possibly sloppy codegen' do
        let(:vendor_slug) { 'unsupported-vendor' }
        let(:stub_vendor_creds) { nil }

        it 'raises ArgumentError' do
          expect do
            command.invoke(:setup_webhooks, [],
                           { vendor: 'invalid' })
          end.to raise_error(ArgumentError, /Unsupported vendor: invalid/)
        end
      end
    end
  end

  # LAR-334: the devkit blueprint commands are deprecated shims over the
  # `blueprint:` namespace. These examples run the real BlueprintCmd code and
  # stub only the shell-out (`run`), so they fail if the devkit command keeps
  # its own implementation or delegates with the wrong platform.
  describe 'deprecated blueprint commands' do
    let(:shell_calls) { [] }

    # Wrap .new on both command classes so every instance Thor builds (invoke
    # instantiates a fresh one) records its shell-outs instead of running them.
    # Stubbing per instance, not with any_instance, keeps Thor from registering
    # the stub as a command. Devkit calls are tagged so the examples can assert
    # the devkit command no longer shells out itself.
    def record_shell_calls(klass, calls, tag: nil)
      allow(klass).to receive(:new).and_wrap_original do |original, *args, **kwargs|
        original.call(*args, **kwargs).tap do |instance|
          allow(instance).to receive(:run) do |*cmd_args, **_run_opts|
            calls << [tag, cmd_args.join(' ')].compact.join(': ')
            true
          end
        end
      end
    end

    # A Thor failure inside the delegated command calls `exit`, and RSpec does
    # not rescue SystemExit: the run stops with no failure listed. Surface it as
    # an ordinary error so the example fails with a reason.
    def invoke_without_exit(command_name, opts)
      command.invoke(command_name, [], **opts)
    rescue SystemExit => e
      raise "#{command_name} exited with status #{e.status}"
    end

    before do
      record_shell_calls(described_class, shell_calls, tag: 'devkit')
      record_shell_calls(LarCity::CLI::BlueprintCmd, shell_calls)
    end

    describe '#check_blueprint' do
      subject(:run_command) { invoke_without_exit(:check_blueprint, command_opts) }

      around do |example|
        with_modified_env(RENDER_WORKSPACE_ID: 'tea-test-workspace') { example.run }
      end

      it 'warns that the command moved to blueprint:check' do
        expect { run_command }.to output(%r{devkit:check-blueprint.*deprecated.*blueprint:check}m).to_stdout
      end

      it 'validates the Render blueprint through blueprint:check' do
        expect { run_command }.to output.to_stdout
        expect(shell_calls).to include(a_string_starting_with('render blueprints validate'))
        expect(shell_calls).not_to include(a_string_starting_with('devkit:'))
      end
    end

    describe '#get_blueprint' do
      subject(:run_command) { invoke_without_exit(:get_blueprint, command_opts) }

      context 'with an unsupported platform' do
        let(:command_opts) { { platform: 'render' } }

        it 'raises the blueprint:get not-implemented error' do
          expect { run_command }.to raise_error(NotImplementedError, %r{blueprint:get}).and output.to_stdout
        end
      end

      context 'with digitalocean and output options' do
        let(:command_opts) { { platform: 'digitalocean', verbose: true, dry_run: true } }

        before do
          allow(DigitalOcean::Utils).to receive_messages(app_id!: 'app-123', access_token!: 'test-token')
          allow(File).to receive(:write).and_call_original
        end

        it 'passes --verbose through to the doctl spec request' do
          expect { run_command }.to output(%r{blueprint:get}).to_stdout
          expect(shell_calls).to include(a_string_matching(%r{doctl apps spec get app-123 .*--verbose}))
        end

        it 'honours --dry-run by not writing the spec file' do
          expect { run_command }.to output.to_stdout
          expect(File).not_to have_received(:write).with(a_string_matching(%r{app\..*yaml\z}), anything)
        end
      end
    end
  end
end
