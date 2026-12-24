# frozen_string_literal: true

require 'rb_sys/extensiontask'
require File.expand_path('gem_platform', __dir__)

# Load gemspec directly if GEMSPEC is not already defined.
gemspec = defined?(GEMSPEC) ? GEMSPEC : Gem::Specification.load('arrolio.gemspec')

RbSys::ExtensionTask.new('arrolio_native', gemspec) do |ext|
  ext.lib_dir = 'lib/arrolio'
  # Linux glibc gems are stamped `*-linux-gnu` (arm: `arm-linux-gnueabihf`)
  # so `gem install` on musl resolves the `-musl` gem; see
  # rakelib/gem_platform.rb.
  ext.cross_compiling { |spec| Arrolio::GemPlatform.stamp(spec) }
end
