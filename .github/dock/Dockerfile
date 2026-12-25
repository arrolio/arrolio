# Extends the rbsys rake-compiler-dock 1.13 image with the Ruby 4.1.0 final
# cross-ruby (RUBY_ABI_VERSION 8).
#
# The rbsys/*:docker-rake-compiler-dock-1.13 images shipped the
# 4.1.0-preview1 cross-ruby (RUBY_ABI_VERSION 7). rake-compiler-dock
# 1.13.0.rc2 switched its template to the 4.1 preview2 cross-ruby (and the
# ruby source patches to patches2/ruby-4.1.0-preview2); this overlay builds
# the 4.1.0 final cross-ruby with the same steps, so the 4.1 binaries match
# the Ruby 4.1.0 that ruby/setup-ruby installs.
#
# Build args:
#   BASE_IMAGE     rbsys/<platform>:docker-rake-compiler-dock-1.13
#   DOCK_PLATFORM  the rake-compiler-dock platform name (e.g. x86_64-linux)
ARG BASE_IMAGE
FROM ${BASE_IMAGE}

ARG DOCK_PLATFORM

# Patch the Ruby 4.1.0 sources for the cross build and cache the
# patched tarball where rake-compiler's cross-ruby task looks for it
# (verbatim from rake-compiler-dock 1.13.0.rc2's Dockerfile.mri.erb).
USER rubyuser
COPY patches2/ruby-4.1.0 /tmp/patches2/ruby-4.1.0
USER root
RUN curl -SL http://cache.ruby-lang.org/pub/ruby/4.1/ruby-4.1.0.tar.gz | tar -xzC /root/ && \
    cd /root/ruby-4.1.0 && \
    git apply /tmp/patches2/ruby-4.1.0/*.patch && \
    cd /root && \
    mkdir -p /usr/local/rake-compiler/sources/ && \
    tar czf /usr/local/rake-compiler/sources/ruby-4.1.0.tar.gz ruby-4.1.0 && \
    chown rubyuser /usr/local/rake-compiler -R && \
    rm -rf /root/ruby-4.1.0 /tmp/patches2

COPY add-ruby-4.1.sh /usr/local/bin/add-ruby-4.1.sh
RUN chmod +x /usr/local/bin/add-ruby-4.1.sh

USER rubyuser
RUN /usr/local/bin/add-ruby-4.1.sh "$DOCK_PLATFORM"

# The 4.1 cross-ruby is built; ruby-compiler builds 3.4-4.1 by default.
ENV RUBY_CC_VERSION=4.1.0:4.0.7:3.4.11

USER root
