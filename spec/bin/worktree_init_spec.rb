# frozen_string_literal: true

require 'fileutils'
require 'open3'
require 'tmpdir'

# Contract for bin/worktree-init, run against a throwaway repository rather than this one.
#
# Each example builds a bare "origin" and a "main" checkout in a tmpdir, copies the real
# script into it, and puts shims for mise, direnv, bundle and yarn first on PATH. The
# shims log every call and keep just enough state (trusted, allowed, installed) to make a
# second run observable, so the examples can tell "did the work" from "had nothing to do"
# without touching the real toolchain. No git-crypt here: the fixture has no
# .gitattributes, so the key the script installs is only ever copied, never used.
RSpec.describe 'bin/worktree-init' do
  let(:script_source) { File.expand_path('../../bin/worktree-init', __dir__) }

  # Values that must never appear in the script's output.
  let(:secrets) do
    {
      '.env.local' => "export RUBY_ENV=development\nexport LOCAL_TOKEN=local-sentinel-0001\n",
      '.env.test.local' => "export TEST_TOKEN=test-sentinel-0002\n",
      '.env.production.local' => "export PROD_TOKEN=prod-sentinel-0003\n",
      'config/credentials/development.key' => "dev-key-sentinel-0004\n",
      'config/credentials/test.key' => "test-key-sentinel-0005\n",
      'config/credentials/production.key' => "prod-key-sentinel-0006\n",
      'config/credentials/staging.key' => "staging-key-sentinel-0007\n",
      'config/credentials/git-crypt.key' => "gitcrypt-key-sentinel-0008\n",
      'config/credentials/lab.key' => "lab-key-sentinel-0010\n",
      'config/credentials/beta.key' => "beta-key-sentinel-0011\n",
      '.env.lab.local' => "export LAB_TOKEN=lab-sentinel-0012\n",
    }
  end

  around do |example|
    # realpath: on macOS the tmpdir is behind a /var -> /private/var symlink, and git
    # reports the resolved path, so every comparison below must use it too.
    Dir.mktmpdir('worktree-init-spec') do |dir|
      @root = File.realpath(dir)
      example.run
    end
  end

  let(:root) { @root }
  let(:main) { File.join(root, 'main') }
  let(:origin) { File.join(root, 'origin.git') }
  let(:shims) { File.join(root, 'shims') }
  let(:shim_state) { File.join(root, 'shim-state') }
  let(:shim_log) { File.join(root, 'shim.log') }
  let(:worktrees) { File.join(root, 'main-worktrees') }
  let(:dev_local) do
    <<~ENV
      # comment line kept as is
      export APP_DATABASE_USER=dev-db-user-sentinel-0009
      export PROJECT_ROOT="#{main}"
      export OTHER=kept
    ENV
  end

  def sh!(*cmd, chdir:)
    out, status = Open3.capture2e(*cmd, chdir:)
    raise "#{cmd.join(' ')} failed:\n#{out}" unless status.success?

    out.strip
  end

  def write(path, content, mode: 0o644)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
    File.chmod(mode, path)
  end

  def write_shims
    write(File.join(shims, 'mise'), <<~SH, mode: 0o755)
      #!/bin/bash
      echo "mise $*" >> "$SHIM_LOG"
      marker="$SHIM_STATE/mise-trusted$(echo "$PWD" | tr / _)"
      case "$1" in
        trust)
          if [[ "${2:-}" == "--show" ]]; then
            if [[ -f "$marker" ]]; then echo "$PWD: trusted"; else echo "$PWD: untrusted"; fi
          else
            touch "$marker"
          fi ;;
        exec) shift; [[ "$1" == "--" ]] && shift; exec "$@" ;;
        *) exit 0 ;;
      esac
    SH
    write(File.join(shims, 'direnv'), <<~SH, mode: 0o755)
      #!/bin/bash
      echo "direnv $*" >> "$SHIM_LOG"
      marker="$SHIM_STATE/direnv-allowed$(echo "$PWD" | tr / _)"
      case "$1" in
        status)
          echo "Found RC path $PWD/.envrc"
          if [[ -f "$marker" ]]; then echo "Found RC allowed 0"; else echo "Found RC allowed 1"; fi ;;
        allow) touch "$marker" ;;
        exec)
          # A stand-in for .envrc: derive PROJECT_ROOT, then let the env files override it.
          cd "$2" || exit 1; shift 2
          export PROJECT_ROOT="$(git rev-parse --show-toplevel)"
          set -a
          for f in .env.local .env.development.local; do [[ -f "$f" ]] && . "./$f"; done
          set +a
          exec "$@" ;;
      esac
    SH
    write(File.join(shims, 'bundle'), <<~SH, mode: 0o755)
      #!/bin/bash
      echo "bundle $*" >> "$SHIM_LOG"
      case "$1" in
        check) [[ -f "$SHIM_STATE/bundled" ]] ;;
        install) touch "$SHIM_STATE/bundled" ;;
        exec) exit "${FAKE_THOR_STATUS:-0}" ;;
      esac
    SH
    write(File.join(shims, 'yarn'), <<~SH, mode: 0o755)
      #!/bin/bash
      echo "yarn $*" >> "$SHIM_LOG"
      [[ "$1" == "install" ]] && mkdir -p node_modules && touch node_modules/.yarn-state.yml
      exit 0
    SH
  end

  def build_fixture
    FileUtils.mkdir_p([shims, shim_state])
    write_shims
    sh!('git', 'init', '--quiet', '--bare', '--initial-branch=main', origin, chdir: root)
    sh!('git', 'init', '--quiet', '--initial-branch=main', main, chdir: root)
    write(File.join(main, 'bin/worktree-init'), File.read(script_source), mode: 0o755)
    write(File.join(main, 'bin/rails'), <<~SH, mode: 0o755)
      #!/bin/bash
      echo "rails $*" >> "$SHIM_LOG"
      mkdir -p app/assets/builds && touch app/assets/builds/tailwind.css
    SH
    write(File.join(main, '.gitignore'), <<~IGNORE)
      /.env.*
      !/.env.development
      /config/credentials/*.key
      /app/assets/builds/*
      /node_modules
    IGNORE
    write(File.join(main, '.env.development'), "export RUBY_ENV=development\n")
    write(File.join(main, 'yarn.lock'), "# fixture\n")
    sh!('git', 'add', '-A', chdir: main)
    sh!('git', '-c', 'user.name=t', '-c', 'user.email=t@example.com', 'commit', '--quiet', '-m', 'init', chdir: main)
    sh!('git', 'remote', 'add', 'origin', origin, chdir: main)
    sh!('git', 'push', '--quiet', '-u', 'origin', 'main', chdir: main)
    sh!('git', 'remote', 'set-head', 'origin', 'main', chdir: main)
    secrets.each { |path, content| write(File.join(main, path), content, mode: 0o600) }
    write(File.join(main, '.env.development.local'), dev_local, mode: 0o600)
  end

  def run_init(*args, env: {})
    path = "#{shims}:#{ENV.fetch('PATH')}"
    # The caller's shell usually has the main checkout's env loaded. Pin that here so
    # the self-check has to prove the worktree's own env files set these.
    base = { 'PATH' => path, 'SHIM_LOG' => shim_log, 'SHIM_STATE' => shim_state, 'GITCRYPT_KEY_FILE' => nil,
             'APP_DATABASE_USER' => 'inherited-from-caller', 'PROJECT_ROOT' => main, }
    # /bin/bash, not the shebang's `env bash`: on macOS that is bash 3.2, the oldest shell
    # the script promises to support, while PATH usually finds a newer one.
    Open3.capture2e(base.merge(env), '/bin/bash', File.join(main, 'bin/worktree-init'), *args, chdir: main)
  end

  def shim_calls
    File.exist?(shim_log) ? File.readlines(shim_log, chomp: true) : []
  end

  before { build_fixture }

  describe 'a fresh worktree' do
    let(:worktree) { File.join(worktrees, 'tmp-a') }

    it 'succeeds and leaves git status clean' do
      out, status = run_init('tmp-a')
      expect(status).to be_success, out
      expect(sh!('git', 'status', '--porcelain', chdir: worktree)).to eq('')
    end

    it 'trusts mise and allows direnv at the worktree path' do
      run_init('tmp-a')
      expect(shim_calls).to include('mise trust', 'direnv allow')
    end

    it 'copies the local env files and the development and test credential keys' do
      run_init('tmp-a')
      %w[.env.local .env.test.local .env.development.local config/credentials/development.key
         config/credentials/test.key].each do |path|
        expect(File).to exist(File.join(worktree, path)), "#{path} was not copied"
      end
    end

    # An allowlist, not a denylist: a deployed environment's secrets (lab, beta, and any
    # added later) and the repo's git-crypt master key have no place in a feature worktree.
    it 'copies no other secrets' do
      run_init('tmp-a')
      %w[.env.production.local .env.lab.local config/credentials/production.key config/credentials/staging.key
         config/credentials/lab.key config/credentials/beta.key config/credentials/git-crypt.key].each do |path|
        expect(File).not_to exist(File.join(worktree, path)), "#{path} should not be copied"
      end
    end

    it 'refuses a worktree name that could inject a line into a sourced env file' do
      out, status = run_init("bad\nname", '--no-install')
      expect(status).not_to be_success
      expect(out).to include('cannot be written into an env file')
      expect(Dir).not_to exist(worktrees)
    end

    it 'keeps copied files private to the owner' do
      run_init('tmp-a')
      mode = File.stat(File.join(worktree, 'config/credentials/development.key')).mode & 0o777
      expect(mode).to eq(0o600)
    end

    it 'rewrites PROJECT_ROOT in copied files to the worktree path and leaves other lines alone' do
      run_init('tmp-a')
      expect(File.read(File.join(worktree, '.env.development.local'))).to eq(<<~ENV)
        # comment line kept as is
        export APP_DATABASE_USER=dev-db-user-sentinel-0009
        export PROJECT_ROOT="#{worktree}"
        export OTHER=kept
      ENV
    end

    it 'never prints secret file contents' do
      out, = run_init('tmp-a')
      leaked = secrets.values.map(&:strip).map { |v| v.split('=').last } + ['dev-db-user-sentinel-0009']
      leaked.each { |value| expect(out).not_to include(value) }
    end

    it 'installs gems and packages and builds the CSS' do
      run_init('tmp-a')
      expect(shim_calls).to include('bundle install', 'yarn install', 'rails tailwindcss:build')
      expect(File).to exist(File.join(worktree, 'app/assets/builds/tailwind.css'))
    end

    it 'skips all three installs with --no-install' do
      out, status = run_init('tmp-a', '--no-install')
      expect(status).to be_success, out
      expect(shim_calls.grep(%r{\A(bundle install|yarn|rails)})).to be_empty
    end

    it 'passes the self-check, including thor -T' do
      out, status = run_init('tmp-a')
      expect(status).to be_success, out
      expect(out).to include('PROJECT_ROOT is the worktree path', 'APP_DATABASE_USER is set')
      expect(shim_calls).to include('bundle exec thor -T')
    end

    it 'ends without the manual checklist' do
      out, = run_init('tmp-a')
      expect(out).not_to include('mise trust && direnv allow')
    end
  end

  describe 'running a second time' do
    let(:worktree) { File.join(worktrees, 'tmp-a') }

    before { run_init('tmp-a') }

    it 'reports nothing to do and repeats no setup' do
      File.delete(shim_log)
      out, status = run_init('tmp-a')
      expect(status).to be_success, out
      expect(out).to include('Nothing to do')
      expect(shim_calls.grep(%r{\A(mise trust\z|direnv allow|bundle install|yarn install|rails)})).to be_empty
    end

    it 'leaves a file that already exists in the worktree untouched' do
      local = File.join(worktree, '.env.local')
      File.write(local, "export RUBY_ENV=development\nexport LOCAL_TOKEN=edited\n")
      run_init('tmp-a')
      expect(File.read(local)).to include('LOCAL_TOKEN=edited')
    end
  end

  describe 'the self-check' do
    let(:worktree) { File.join(worktrees, 'tmp-a') }

    before { run_init('tmp-a', '--no-install') }

    it 'fails when the worktree env still points PROJECT_ROOT at the main checkout' do
      File.write(File.join(worktree, '.env.development.local'), dev_local)
      out, status = run_init('tmp-a', '--no-install')
      expect(status).not_to be_success
      expect(out).to include('PROJECT_ROOT')
    end

    it 'fails when the env layer did not load the sentinel key' do
      File.write(File.join(worktree, '.env.development.local'), "export PROJECT_ROOT=\"#{worktree}\"\n")
      out, status = run_init('tmp-a', '--no-install')
      expect(status).not_to be_success
      expect(out).to include('APP_DATABASE_USER')
    end

    it 'fails when thor -T does not run' do
      out, status = run_init('tmp-a', env: { 'FAKE_THOR_STATUS' => '1' })
      expect(status).not_to be_success
      expect(out).to include('thor -T')
    end
  end

  describe 'an existing branch' do
    def commit_on_branch(branch)
      sh!('git', 'checkout', '--quiet', '-b', branch, chdir: main)
      sh!('git', '-c', 'user.name=t', '-c', 'user.email=t@example.com', 'commit', '--quiet', '--allow-empty',
          '-m', "work on #{branch}", chdir: main)
      sha = sh!('git', 'rev-parse', 'HEAD', chdir: main)
      sh!('git', 'checkout', '--quiet', 'main', chdir: main)
      sha
    end

    it 'checks out a branch that exists only on origin at its own head' do
      sha = commit_on_branch('feature/remote-only')
      sh!('git', 'push', '--quiet', 'origin', 'feature/remote-only', chdir: main)
      sh!('git', 'branch', '--quiet', '-D', 'feature/remote-only', chdir: main)

      out, status = run_init('tmp-b', 'feature/remote-only', '--no-install')
      expect(status).to be_success, out
      wt = File.join(worktrees, 'tmp-b')
      expect(sh!('git', 'rev-parse', 'HEAD', chdir: wt)).to eq(sha)
      expect(sh!('git', 'rev-parse', '--abbrev-ref', '@{upstream}', chdir: wt)).to eq('origin/feature/remote-only')
    end

    it 'checks out a local branch at its own head' do
      sha = commit_on_branch('feature/local')
      out, status = run_init('tmp-b', 'feature/local', '--no-install')
      expect(status).to be_success, out
      expect(sh!('git', 'rev-parse', 'HEAD', chdir: File.join(worktrees, 'tmp-b'))).to eq(sha)
    end
  end
end
