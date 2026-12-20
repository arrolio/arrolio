# frozen_string_literal: true

require 'rubygems/package'

# Builds the lib-only x64-mingw32 platform stub: legacy MinGW Rubies (the
# newest x64-mingw32 Ruby is 3.0) cannot load the precompiled extension,
# and the no-op extconf emits a Makefile that compiles nothing, so the
# stub installs the pure-Ruby engine and Arrolio::Native reports
# unavailable.
spec = Gem::Specification.load('arrolio.gemspec')
spec.platform = Gem::Platform.new('x64-mingw32')
spec.extensions = []
spec.files = spec.files.reject { |f| f.start_with?('ext/') }
Gem::Package.build(spec)
