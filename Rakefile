# frozen_string_literal: true

require 'bundler/gem_tasks'
require 'rspec/core/rake_task'
require 'rubocop/rake_task'

RSpec::Core::RakeTask.new(:spec)
RuboCop::RakeTask.new

task default: [:spec, :rubocop]

GEMSPEC = Gem::Specification.load('arrolio.gemspec')

# Load rake tasks from rakelib/ (native extension compile task).
Dir.glob('rakelib/*.rake').each { |r| load r }

namespace :gem do
  desc 'Build the source gem (compiles the extension on install)'
  task 'native:any' do
    sh 'rake gem:platform:any gem'
  end

  desc 'Define the gem task to build on any platform (compile on install)'
  task 'platform:any' do
    spec = Gem::Specification.load('arrolio.gemspec').dup
    task = Gem::PackageTask.new(spec)
    task.define
  end
end

namespace :flavor do
  GENERATOR = File.expand_path('scripts/xsl_to_config.rb', __dir__)

  desc 'Regenerate flavor config from an XSL stylesheet (XSL=, OUT=)'
  task :generate do
    xsl = ENV.fetch('XSL') { raise 'Set XSL= to the stylesheet path' }
    out = ENV.fetch('OUT') { raise 'Set OUT= to the flavor directory' }
    sh "bundle exec ruby #{GENERATOR} #{File.expand_path(xsl)} #{File.expand_path(out)}"
  end
end

namespace :parity do
  desc 'Render the OIML r060/1 fixture and diff against the reference PDF'
  task :check do
    sh 'bundle exec ruby -Ilib scripts/parity_check.rb'
  end

  desc 'Show per-page text diff (PAGE=5 or PAGE=5,6,7)'
  task :diff do
    pages = ENV['PAGE']&.split(',')&.map(&:strip)
    cmd = 'bundle exec ruby -Ilib scripts/parity_diff.rb'
    cmd += " #{pages.join(' ')}" if pages&.any?
    sh cmd
  end
end

namespace :schema do
  desc 'Validate every schema fixture (valid pass, invalid fail)'
  task :validate do
    sh 'bundle', 'exec', 'ruby', 'scripts/validate_schemas.rb'
  end
end

namespace :layout do
  desc 'Diff two layout.json PSM documents (EXPECTED= ACTUAL=)'
  task :diff do
    expected = ENV.fetch('EXPECTED') { raise 'Set EXPECTED= to the golden layout.json' }
    actual = ENV.fetch('ACTUAL') { raise 'Set ACTUAL= to the candidate layout.json' }
    sh 'ruby', 'scripts/layout_json_diff.rb', File.expand_path(expected), File.expand_path(actual)
  end

  desc 'Emit the OIML r060/1 layout.json (PSM) to tmp/oiml.layout.json and validate it'
  task :emit do
    sh 'bundle', 'exec', 'ruby', '-Ilib', 'scripts/emit_layout_json.rb'
  end

  desc 'Verify the layout.json golden suite (GENERATE=1 rewrites the goldens)'
  task :golden do
    sh 'bundle', 'exec', 'ruby', '-Ilib', 'scripts/layout_golden.rb'
  end
end
