# frozen_string_literal: true

require File.expand_path('lib/arrolio/version', __dir__)

Gem::Specification.new do |spec|
  spec.name = 'arrolio'
  spec.version = Arrolio::VERSION
  spec.authors = ['Ribose Inc.']
  spec.email = ['open.source@ribose.com']

  spec.summary = 'FOP-like paged layout engine for Ruby — renders to PDF via Pdfrb'
  spec.description = <<~HEREDOC
    Arrolio is a paged-media layout engine: it takes a content tree
    plus a layout spec (page templates, styles, flows) and produces a
    sequence of laid-out pages, which a renderer then emits — by
    default to PDF bytes via the sibling `pdfrb` gem.

    Arrolio is the middle layer of a three-library stack:

      * `pdfrb`     — pure-Ruby PDF library (bytes <-> model).
      * `arrolio`  — FOP-like paged layout (this gem; depends on pdfrb).
      * `loom`      — multi-target layout compiler (separate gem; emits
                      to Arrolio, CSS, XSL-FO, IDML).

    Arrolio itself owns: page templates, threaded flows, Knuth-Plass
    line and page breaking, tables, lists, SVG, page-model selection,
    running headers/footers, and the rendering pipeline. It does not
    own the PDF byte format (Pdfrb does) or any DSL (Loom does).
  HEREDOC

  spec.homepage = 'https://github.com/arrolio/arrolio-ruby'
  spec.license = 'BSD-2-Clause'
  spec.required_ruby_version = '>= 3.4.0'

  spec.metadata['homepage_uri'] = spec.homepage
  spec.metadata['source_code_uri'] = 'https://github.com/arrolio/arrolio-ruby'
  spec.metadata['changelog_uri'] = 'https://github.com/arrolio/arrolio-ruby/blob/main/CHANGELOG.md'
  spec.metadata['bug_tracker_uri'] = 'https://github.com/arrolio/arrolio-ruby/issues'
  spec.metadata['rubygems_mfa_required'] = 'true'

  spec.files = Dir.chdir(__dir__) do
    `git ls-files -z`.split("\x0").reject do |f|
      (f == __FILE__) ||
        f.match(%r{\A(?:(?:bin|test|spec|features)/|\.(?:git|travis|circleci)|appveyor)}) ||
        f.start_with?('flavors/', 'ext/arrolio_native/target/')
    end
  end
  spec.bindir = 'exe'
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ['lib']

  # Rust native extension (magnus/rb-sys); precompiled platform gems carry
  # the compiled extension, the ruby-platform gem compiles it on install.
  spec.extensions = ['ext/arrolio_native/extconf.rb']

  spec.add_dependency 'eikogram-pdf', '~> 0.8', '>= 0.8.15'
  spec.add_dependency 'fontisan', '~> 0.4', '>= 0.4.66'
  spec.add_dependency 'fontist', '~> 3.0'
  spec.add_dependency 'leptris', '~> 1.10', '>= 1.10.12.0'
  # lutaml arrives through mml. 0.12.48 regressed its platform gems to
  # Ruby < 4.1.dev (0.12.47 is < 4.2.dev), which pushes Ruby 4.1 installs
  # onto a source build that fails (lutaml/lutaml#1957). Keep the resolution
  # on the 4.1-capable release until that is restored.
  spec.add_dependency 'lutaml', '>= 0.12.44', '< 0.12.48'
  spec.add_dependency 'mml', '~> 2.4', '>= 2.4.20'
  spec.add_dependency 'moxml', '~> 0.6', '>= 0.6.72'
  spec.add_dependency 'parsanol', '~> 1.8', '>= 1.8.21.2'
  spec.add_dependency 'rb_sys', '~> 0.9.130'
  spec.add_dependency 'rexml', '>= 3.4.5'
end
