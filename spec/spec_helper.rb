# frozen_string_literal: true

require 'arrolio'

# Ruby 4.0 replaced Ractor#take with Ractor#value.
def ractor_value(ractor)
  if Ractor.method_defined?(:value)
    ractor.value
  else
    ractor.take
  end
end

RSpec.configure do |config|
  config.example_status_persistence_file_path = '.rspec_status'
  config.disable_monkey_patching!
  config.expect_with :rspec do |c|
    c.syntax = :expect
  end

  # :parallel examples need working Ractors; :native examples need the
  # compiled extension (the source gem and JRuby/TruffleRuby run without it).
  config.before(:each, :parallel) do
    skip 'Ractors unavailable here' unless Arrolio::Parallel.parallel_available?
  end
  config.before(:each, :native) do
    skip 'native extension unavailable' unless Arrolio::Native.available?
  end
end
