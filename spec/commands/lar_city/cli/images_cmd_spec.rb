# frozen_string_literal: true

require 'rails_helper'
require 'commands/lar_city/cli/images_cmd'

module LarCity
  module CLI
    RSpec.describe ImagesCmd, type: :command, skip_in_ci: true do
      subject(:command) { described_class.new([], options) }

let(:options) { { dry_run: dry_run } }
      let(:service_name) { 'web' }
      let(:compose_file_override) { 'compose.yml' }
      let(:dry_run) { true }
      let(:build_output) { %r{Image (.*) Built} }
      let(:push_output) { %r{naming to larcity/accounts-#{service_name}\s} }

      around do |example|
        with_modified_env(
          CONTAINER_REGISTRY_HOST: 'registry.test',
          CONTAINER_NAME_PREFIX: 'accounts',
          COMPOSE_FILE: compose_file_override
        ) { example.run }
      end

      describe '#build' do
        context 'when building an image' do
          let(:build_args) { { service: service_name, dry_run: } }

          it do
            expect { command.invoke(:build, [], **build_args) }.to \
              output(build_output).to_stdout_from_any_process
          end

          it 'reports the image_id' do
            expect { command.invoke(:build, [], **build_args) }.to \
              output(push_output).to_stdout_from_any_process
          end
        end

        context 'when building and pushing an image' do
          let(:build_args) { { service: service_name, dry_run:, push: true } }

          it do
            expect { command.invoke(:build, [], **build_args) }.to \
              output(build_output).to_stdout_from_any_process
          end

          it 'reports the image_id' do
            expect { command.invoke(:build, [], **build_args) }.to \
              output(push_output).to_stdout_from_any_process
          end
        end

        context 'when building an image with override composition' do
          let(:build_args) { { service: service_name, dry_run: } }
          let(:push_output) { %r{naming to registry\.test/accounts-#{service_name}:latest} }
          let(:override_compose_file_path) { Rails.root.join('docker-compose.override.yml').to_s }
          let(:override_content) do
            <<~YAML
              version: '3.8'
              services:
                web:
                  image: ${CONTAINER_REGISTRY_HOST}/${CONTAINER_NAME_PREFIX}-web:latest
                worker:
                  image: ${CONTAINER_REGISTRY_HOST}/${CONTAINER_NAME_PREFIX}-worker:latest
            YAML
          end

          around do |example|
            if File.exist?(override_compose_file_path)
              original_content = File.read(override_compose_file_path)
              begin
                File.write(override_compose_file_path, override_content)
                example.run
              ensure
                File.write(override_compose_file_path, original_content)
              end
            else
              begin
                File.write(override_compose_file_path, override_content)
                example.run
              ensure
                FileUtils.rm(override_compose_file_path)
              end
            end
          end

          it do
            expect { command.invoke(:build, [], **build_args) }.to \
              output(build_output).to_stdout_from_any_process
          end

          it 'reports the image_id', skip: "TODO: [LAR-341] Look into why this is failing" do
            expect { command.invoke(:build, [], **build_args) }.to \
              output(push_output).to_stdout_from_any_process
          end
        end

        context 'with an unsupported service',
                skip: 'TODO: [LAR-343] this test with a "TeamCity Rake Runner Plugin isn\'t compatible with this RSpec version" error message' do
          let(:unsupported_service) { 'redis' }
          let(:unsupported_message) { %r{The specified service \[#{unsupported_service}\] is not supported} }
          let(:build_args) { { service: unsupported_service, dry_run: } }

          it 'raises the expected error' do
            expect do
              command.invoke(:build, [], **build_args)
            end.to raise_error(SystemExit)
          end

          it 'outputs the expected message' do
            expect { command.invoke(:build, [], **build_args) }.to \
              output(unsupported_message).to_stdout_from_any_process
          end
        end
      end

      describe '#container_tag' do
        subject(:result) { command.send(:container_tag, service: service_name) }

        let(:expected_tag) { "registry.test/accounts-#{service_name}" }

        it { expect(result).to eq(expected_tag) }

        context "with the compose file override" do
          let(:compose_file_override) { 'compose.yml:compose.override.yml' }
          let(:override_content) do
            <<~YAML
              version: '3.8'
              services:
                web:
                  image: ${CONTAINER_REGISTRY_HOST}/${CONTAINER_NAME_PREFIX}-override-web:latest
                worker:
                  image: ${CONTAINER_REGISTRY_HOST}/${CONTAINER_NAME_PREFIX}-override-worker:latest
            YAML
          end
          let(:expected_tag) { "registry.test/accounts-override-#{service_name}" }

          around do |example|
            override_config = Rails.root.join(compose_file_override.split(':').last).to_s
            if File.exist?(override_config)
              original_content = File.read(override_config)
              begin
                File.write(override_config, override_content)
                example.run
              ensure
                File.write(override_config, original_content)
              end
            else
              begin
                File.write(override_config, override_content)
                example.run
              ensure
                FileUtils.rm(override_config)
              end
            end
          end

          it "return the expected registry tag",
             skip: "TODO: [LAR-344] make this pass once docker compose config is working as needed" do
            expect(result).to eq(expected_tag)
          end
        end
      end

      describe '#container_name' do
        subject(:result) { command.send(:container_name, service: service_name) }

        let(:expected_name) { "registry.test/accounts-#{service_name}" }

        it { expect(result).to eq(expected_name) }
      end
    end

    # Kept out of the skip_in_ci group above: parsing build output needs no
    # docker daemon or compose files, so CI can run it.
    RSpec.describe ImagesCmd, type: :command do
      describe '#built_image_id' do
        subject(:image_id) { described_class.new([], {}).send(:built_image_id, output) }

        context 'with BuildKit output naming the image' do
          let(:output) do
            <<~OUTPUT
              #12 exporting to image
              #12 exporting layers done
              #12 writing image sha256:0123abcd done
              #12 naming to registry.fly.io/cami-lab-worker:latest done
              #12 DONE 0.1s
              Image registry.fly.io/cami-lab-worker:latest Built
            OUTPUT
          end

          it { expect(image_id).to eq('registry.fly.io/cami-lab-worker:latest') }
        end

        context 'with more than one image named' do
          let(:output) { "naming to registry.test/accounts-web:latest\nnaming to registry.test/accounts-web:v2\n" }

          it('returns the first') { expect(image_id).to eq('registry.test/accounts-web:latest') }
        end

        context 'without a naming line' do
          let(:output) { "Image accounts-web Built\n" }

          it { expect(image_id).to be_nil }
        end

        context 'when the result is not captured output' do
          let(:output) { nil }

          it { expect(image_id).to be_nil }
        end
      end
    end
  end
end

