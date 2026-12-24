# frozen_string_literal: true

module Arrolio
  # Build-time platform stamping for Linux glibc gems.
  #
  # RubyGems' `Gem::Platform#===` treats a versionless linux gem platform
  # (`x86_64-linux`, `aarch64-linux`, `arm-linux`) as matching a musl
  # runtime as well (`"musl"` is in the linux wildcard list). Both the
  # glibc and the musl gem then match on Alpine, and the resolver can pick
  # the glibc gem. Stamping the glibc gem explicitly — `*-linux-gnu`, and
  # `arm-linux-gnueabihf` for 32-bit ARM — makes `gem === runtime` true on
  # glibc only (`normalized_linux_version` is nil for both) and false on
  # musl. Musl gems keep their `-musl` tag.
  module GemPlatform
    # Matching a libc-versioned linux platform needs RubyGems >= 3.3.22
    # (the same floor rake-compiler applies to `-musl` gems).
    GLIBC_RUBYGEMS_FLOOR = '>= 3.3.22'

    module_function

    # Rewrites +spec.platform+ (and the RubyGems floor) in place for a
    # Linux glibc native gem. Non-Linux and musl platforms are untouched.
    def stamp(spec)
      return spec unless glibc_linux?(spec.platform)

      gnu_version = spec.platform.cpu == 'arm' ? 'gnueabihf' : 'gnu'
      gnu_platform = Gem::Platform.new([spec.platform.cpu, 'linux', gnu_version])
      spec.platform = gnu_platform
      # RubyGems 3.4-3.5 serialize the gem metadata `platform:` from
      # `@original_platform`, and their `platform=` does not replace an
      # already-set `@original_platform` (rake-compiler sets the legacy
      # platform first). Sync it so the metadata matches the filename.
      spec.original_platform = gnu_platform.to_s
      spec.required_rubygems_version =
        if spec.required_rubygems_version == Gem::Requirement.default
          Gem::Requirement.new(GLIBC_RUBYGEMS_FLOOR)
        else
          Gem::Requirement.new(spec.required_rubygems_version, GLIBC_RUBYGEMS_FLOOR)
        end
      spec
    end

    def glibc_linux?(platform)
      platform.os == 'linux' && !platform.version.to_s.include?('musl')
    end
  end
end
