# frozen_string_literal: true

source 'https://rubygems.org'

# The rb-sys-dock cross-compilation container only needs the extension build
# dependencies; runtime dependencies (parsanol, nokogiri, fontist, ...) are
# declared by the gemspec and resolve at install time.
if ENV['RB_SYS_DOCK_TMPDIR'].to_s.empty?
  gemspec
else
  gem 'rb_sys', '~> 0.9.39'
end

gem 'pry', '~> 0.14'
gem 'rake', '~> 13.0'
gem 'rake-compiler', '~> 1.2'
gem 'rspec', '~> 3.13'
gem 'rubocop', '~> 1.75'
gem 'rubocop-performance', '~> 1.23'
gem 'rubocop-rake', '~> 0.7'
gem 'rubocop-rspec', '~> 3.5'

gem 'json_schemer', '~> 2.5'
gem 'rexml'
