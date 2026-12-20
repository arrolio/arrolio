# frozen_string_literal: true

require 'rb_sys/extensiontask'

# Load gemspec directly if GEMSPEC is not already defined.
gemspec = defined?(GEMSPEC) ? GEMSPEC : Gem::Specification.load('arrolio.gemspec')

RbSys::ExtensionTask.new('arrolio_native', gemspec) do |ext|
  ext.lib_dir = 'lib/arrolio'
end
