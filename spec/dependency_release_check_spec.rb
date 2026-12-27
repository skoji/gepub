require 'fileutils'
require 'open3'
require 'tmpdir'

describe 'check-dependency-release.sh', skip: (Gem.win_platform? && 'the script only runs on the Ubuntu runner') do
  SCRIPT = File.expand_path('../.github/scripts/check-dependency-release.sh', __dir__)
  DEPENDABOT = 'dependabot[bot]'
  HUMAN = 'Some Human'

  around do |example|
    Dir.mktmpdir('gepub_release_check') do |dir|
      @repo = File.join(dir, 'repo')
      @output = File.join(dir, 'github_output')
      example.run
    end
  end

  before do
    Dir.mkdir(@repo)
    git 'init', '-q'
    git 'symbolic-ref', 'HEAD', 'refs/heads/main'
    git 'config', 'user.name', HUMAN
    git 'config', 'user.email', 'human@example.com'
    git 'config', 'commit.gpgsign', 'false'
    git 'config', 'tag.gpgsign', 'false'
    write 'lib/gepub/version.rb', %(module GEPUB\n  VERSION = "2.0.2"\nend\n)
    write 'lib/gepub.rb', "# gepub\n"
    write 'gepub.gemspec', gemspec
    write 'Gemfile', "gemspec\n"
    write '.github/workflows/test.yml', "name: Test\n"
    commit 'Initial release', author: HUMAN
    git 'tag', 'v2.0.2'
  end

  def env
    {
      'GIT_CONFIG_GLOBAL' => File::NULL,
      'GIT_CONFIG_NOSYSTEM' => '1',
      'GIT_DIR' => nil,
      'GIT_WORK_TREE' => nil,
      'GIT_INDEX_FILE' => nil,
      'GITHUB_OUTPUT' => @output
    }
  end

  def git(*args)
    out, err, status = Open3.capture3(env, 'git', *args, chdir: @repo)
    raise "git #{args.join(' ')} failed: #{err}" unless status.success?

    out
  end

  def write(path, content)
    full = File.join(@repo, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, content)
  end

  def commit(message, author:)
    git 'add', '-A'
    git 'commit', '-q', '-m', message, "--author=#{author} <author@example.com>"
  end

  def gemspec(rubyzip: '< 3.4', rake: '>= 0')
    <<~GEMSPEC
      Gem::Specification.new do |s|
        s.add_runtime_dependency "rubyzip", "#{rubyzip}"
        s.add_development_dependency "rake", "#{rake}"
      end
    GEMSPEC
  end

  def update_runtime_dependency(author: DEPENDABOT)
    write 'gepub.gemspec', gemspec(rubyzip: '< 3.8')
    commit 'Update rubyzip requirement', author: author
  end

  def change_workflow(author: HUMAN)
    write '.github/workflows/test.yml', "name: Test everything\n"
    commit 'Change workflow', author: author
  end

  def check
    stdout, stderr, status = Open3.capture3(env, 'bash', SCRIPT, chdir: @repo)
    expect(status).to be_success, "script failed: #{stdout}#{stderr}"
    expect(stdout).not_to be_empty
    File.readlines(@output, chomp: true).map { |line| line.split('=', 2) }.to_h
  end

  def expect_release
    expect(check).to eq('release' => 'true', 'version' => '2.0.3')
  end

  def expect_no_release
    expect(check).to eq('release' => 'false')
  end

  it 'releases the next patch version after a Dependabot runtime dependency update' do
    update_runtime_dependency
    expect_release
  end

  it 'releases when a human commit only touches .github' do
    change_workflow
    update_runtime_dependency
    expect_release
  end

  it 'releases when a human merge commit only brings in .github changes' do
    git 'checkout', '-q', '-b', 'feature'
    change_workflow
    git 'checkout', '-q', 'main'
    git 'merge', '-q', '--no-ff', '-m', 'Merge feature', 'feature'
    update_runtime_dependency
    expect_release
  end

  it 'does not release when a merge commit itself slips in a change outside .github' do
    git 'checkout', '-q', '-b', 'feature'
    change_workflow
    git 'checkout', '-q', 'main'
    git 'merge', '-q', '--no-ff', '--no-commit', 'feature'
    write 'lib/gepub.rb', "# changed while merging\n"
    commit 'Merge feature', author: HUMAN
    update_runtime_dependency
    expect_no_release
  end

  it 'does not release when a human commit touches lib' do
    write 'lib/gepub.rb', "# changed\n"
    commit 'Change library', author: HUMAN
    update_runtime_dependency
    expect_no_release
  end

  it 'does not release when a human commit touches gepub.gemspec' do
    update_runtime_dependency(author: HUMAN)
    expect_no_release
  end

  it 'does not release when one human commit touches both .github and lib' do
    write 'lib/gepub.rb', "# changed\n"
    change_workflow
    update_runtime_dependency
    expect_no_release
  end

  it 'does not release when a human commit moves a file from lib into .github' do
    git 'mv', 'lib/gepub.rb', '.github/gepub.rb'
    commit 'Move library file', author: HUMAN
    update_runtime_dependency
    expect_no_release
  end

  it 'does not release when a Dependabot commit touches other files' do
    write 'lib/gepub.rb', "# changed\n"
    update_runtime_dependency
    expect_no_release
  end

  it 'does not release when only a development dependency changed' do
    write 'gepub.gemspec', gemspec(rake: '>= 13')
    commit 'Update rake requirement', author: DEPENDABOT
    expect_no_release
  end

  it 'does not release when the current version is not tagged' do
    update_runtime_dependency
    git 'tag', '-d', 'v2.0.2'
    expect_no_release
  end

  it 'does not release when the tag is not part of the current history' do
    git 'checkout', '-q', '-b', 'released'
    write 'lib/gepub.rb', "# released from another branch\n"
    commit 'Released elsewhere', author: HUMAN
    git 'tag', '-f', 'v2.0.2'
    git 'checkout', '-q', 'main'
    update_runtime_dependency
    expect_no_release
  end

  it 'does not release when there is no commit since the tag' do
    expect_no_release
  end
end
