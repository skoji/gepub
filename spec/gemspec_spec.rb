require File.dirname(__FILE__) + '/spec_helper'

describe 'gepub.gemspec' do
  let(:gemspec) { Gem::Specification.load(File.expand_path('../gepub.gemspec', __dir__)) }

  it 'packages only the library, the executables, the license and the README' do
    unexpected = gemspec.files.reject { |f| f.match?(%r{\A(?:(?:lib|bin)/|LICENSE\.txt\z|README\.md\z)}) }
    expect(unexpected).to be_empty
  end

  it 'packages the files needed to use the gem' do
    expect(gemspec.files).to include('lib/gepub.rb', 'bin/genepub', 'bin/gepuber', 'LICENSE.txt', 'README.md')
  end

  it 'installs the genepub and gepuber executables' do
    expect(gemspec.executables).to contain_exactly('genepub', 'gepuber')
  end
end
