# frozen_string_literal: true

require 'rails_helper'
require 'lar_city/cli/git_ops_helpers'
require 'thor'

RSpec.describe LarCity::CLI::GitOpsHelpers do
  describe '.included' do
    let(:base_class) { Class.new(Thor) }

    before do
      allow(LarCity::CLI::GitOpsHelpers).to receive(:require_thor_options_support!)
    end

    it 'calls require_thor_options_support! and includes necessary modules' do
      base_class.include(LarCity::CLI::GitOpsHelpers)

      expect(LarCity::CLI::GitOpsHelpers).to have_received(:require_thor_options_support!).with(base_class)
      expect(base_class.ancestors).to include(LarCity::CLI::OutputHelpers)
      expect(base_class.ancestors).to include(LarCity::CLI::Runnable)
      expect(base_class.ancestors).to include(LarCity::CLI::GitOpsHelpers::InstanceMethods)
    end

    context 'when included in a non-Thor class' do
      let(:non_thor_class) { Class.new }

      it 'raises an error' do
        # We need to un-mock it for this test
        allow(LarCity::CLI::GitOpsHelpers).to receive(:require_thor_options_support!).and_call_original
        expect do
          non_thor_class.include(LarCity::CLI::GitOpsHelpers)
        end.to raise_error(RuntimeError, /is not a descendant of Thor/)
      end
    end
  end

  describe 'InstanceMethods' do
    let(:dummy_class) do
      Class.new(Thor) do
        include LarCity::CLI::GitOpsHelpers

        # We need to expose the protected methods for testing
        no_commands do
          public :require_gh_cli!, :current_branch, :branches, :branch_in_sync_with_remote?
        end
      end
    end

    let(:dummy_instance) { dummy_class.new }

    describe '#require_gh_cli!' do
      context 'when gh is installed' do
        before do
          allow(dummy_instance).to receive(:run)
                                     .with('which gh > /dev/null 2>&1', mock_return: true, eval: false, inline: true)
                                     .and_return(true)
        end

        it 'returns nil and does not raise an error' do
          expect(dummy_instance.require_gh_cli!).to be_nil
        end
      end

      context 'when gh is not installed' do
        before do
          allow(dummy_instance).to receive(:run)
                                     .with('which gh > /dev/null 2>&1', mock_return: true, eval: false, inline: true)
                                     .and_return(false)
          allow(dummy_instance).to receive(:say_warning)
        end

        it 'warns the user and raises Thor::Error' do
          expect do
            dummy_instance.require_gh_cli!
          end.to raise_error(Thor::Error, 'GitHub CLI (gh) is required but not found in PATH.')
          expect(dummy_instance).to have_received(:say_warning).with(%r{The 'gh' CLI tool is not installed})
        end
      end
    end

    describe '#current_branch' do
      it 'returns the current git branch' do
        allow(dummy_instance).to receive(:`).with('git rev-parse --abbrev-ref HEAD').and_return("main\n")
        expect(dummy_instance.current_branch).to eq('main')
      end

      it 'caches the result' do
        expect(dummy_instance).to receive(:`).with('git rev-parse --abbrev-ref HEAD').once.and_return("main\n")
        dummy_instance.current_branch
        dummy_instance.current_branch
      end
    end

    describe '#branches' do
      let(:git_output) { nil }

      context "with an array of indexed branches" do
        let(:git_output) { "  branch-1\n* main\n  feature/xyz" }

        before do
          allow(dummy_instance).to receive(:`).with('git branch --list').and_return(git_output)
        end

        it "returns an array of arrays with signature: [index, branch_name, branch_opts]" do
          expect(dummy_instance.branches).to \
            eq([
              [0, 'branch-1', {}],
              [1, 'main', {current: true}],
              [2, 'feature/xyz', {}],
            ])
        end
      end

      context "with an empty branch list" do
        let(:git_output) { '' }

        before do
          allow(dummy_instance).to receive(:`).with('git branch --list').and_return(git_output)
        end

        it { expect(dummy_instance.branches).to eq([]) }
      end

      context "with a single branch" do
        let(:git_output) { '* main' }

        before do
          allow(dummy_instance).to receive(:`).with('git branch --list').and_return(git_output)
        end

        it { expect(dummy_instance.branches).to eq([[0, 'main', {current: true}]]) }
      end

      context "with multiple calls" do
        let(:git_output) { "  branch-1\n* main\n  feature/xyz" }

        it 'caches the result' do
          expect(dummy_instance).to receive(:`).with('git branch --list').once.and_return(git_output)
          dummy_instance.branches
          dummy_instance.branches
        end
      end
    end
    describe '#branch_in_sync_with_remote?' do
      # Uses real repositories rather than stubbing git, because the comparison
      # itself (local tip vs. origin/<branch>) is the behavior under test.
      around do |example|
        Dir.mktmpdir do |dir|
          git = lambda do |*args, chdir:|
            system('git', *args, chdir:, out: File::NULL, err: File::NULL) ||
              raise("git #{args.join(' ')} failed")
          end
          remote = File.join(dir, 'remote.git')
          local = File.join(dir, 'local')
          git.call('init', '--bare', '--initial-branch=main', remote, chdir: dir)
          git.call('clone', remote, local, chdir: dir)
          git.call('config', 'user.email', 'spec@example.com', chdir: local)
          git.call('config', 'user.name', 'Spec', chdir: local)
          git.call('commit', '--allow-empty', '-m', 'init', chdir: local)
          git.call('push', 'origin', 'HEAD:main', chdir: local)
          git.call('checkout', '-b', 'feature/x', chdir: local)
          git.call('commit', '--allow-empty', '-m', 'work', chdir: local)
          @git = git
          @local = local
          @remote = remote
          Dir.chdir(local) { example.run }
        end
      end

      context 'when the branch matches its origin sibling' do
        before { @git.call('push', 'origin', 'feature/x', chdir: @local) }

        it { expect(dummy_instance.branch_in_sync_with_remote?('feature/x')).to be(true) }
      end

      context 'when the remote branch was deleted but the local tracking ref is stale' do
        # e.g. the PR was closed and its branch deleted on GitHub, and nobody
        # ran `git fetch --prune`: origin/feature/x still matches the local tip.
        before do
          @git.call('push', 'origin', 'feature/x', chdir: @local)
          @git.call('branch', '-D', 'feature/x', chdir: @remote)
        end

        it { expect(dummy_instance.branch_in_sync_with_remote?('feature/x')).to be(false) }
      end

      context 'when the branch has commits that were never pushed' do
        before do
          @git.call('push', 'origin', 'feature/x', chdir: @local)
          @git.call('commit', '--allow-empty', '-m', 'unpushed', chdir: @local)
        end

        it { expect(dummy_instance.branch_in_sync_with_remote?('feature/x')).to be(false) }
      end

      context 'when the branch is behind its origin sibling' do
        before do
          @git.call('commit', '--allow-empty', '-m', 'ahead on remote', chdir: @local)
          @git.call('push', 'origin', 'feature/x', chdir: @local)
          @git.call('reset', '--hard', 'HEAD~1', chdir: @local)
        end

        it { expect(dummy_instance.branch_in_sync_with_remote?('feature/x')).to be(false) }
      end

      context 'when the branch was never pushed' do
        it { expect(dummy_instance.branch_in_sync_with_remote?('feature/x')).to be(false) }
      end

      context 'when the branch does not exist locally' do
        it { expect(dummy_instance.branch_in_sync_with_remote?('no-such-branch')).to be(false) }
      end
    end
  end
end
