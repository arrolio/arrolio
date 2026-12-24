# Extends the rbsys rake-compiler-dock 1.13 image with the Ruby
# 4.1.0-preview2 cross-ruby (RUBY_ABI_VERSION 8).
#
# The rbsys/*:docker-rake-compiler-dock-1.13 images were built from
# rake-compiler-dock 1.13.0.rc1, whose cross-ruby is Ruby 4.1.0-preview1
# (RUBY_ABI_VERSION 7); Ruby 4.1.0-preview2 was released the day after.
# rake-compiler-dock 1.13.0.rc2 only switched the cross-ruby to preview2
# (and the ruby source patches to patches2/ruby-4.1.0-preview2). This
# overlay applies that same step on top of the rc1 image so the 4.1
# binaries match the Ruby 4.1 that ruby/setup-ruby installs.
#
# Build args:
#   BASE_IMAGE     rbsys/<platform>:docker-rake-compiler-dock-1.13
#   DOCK_PLATFORM  the rake-compiler-dock platform name (e.g. x86_64-linux)
ARG BASE_IMAGE
FROM ${BASE_IMAGE}

ARG DOCK_PLATFORM

# Patch the Ruby 4.1.0-preview2 sources for the cross build and cache the
# patched tarball where rake-compiler's cross-ruby task looks for it
# (verbatim from rake-compiler-dock 1.13.0.rc2's Dockerfile.mri.erb).
USER rubyuser
COPY patches2/ruby-4.1.0-preview2 /tmp/patches2/ruby-4.1.0-preview2
USER root
RUN curl -SL http://cache.ruby-lang.org/pub/ruby/4.1/ruby-4.1.0-preview2.tar.gz | tar -xzC /root/ && \
    cd /root/ruby-4.1.0-preview2 && \
    git apply /tmp/patches2/ruby-4.1.0-preview2/*.patch && \
    cd /root && \
    mkdir -p /usr/local/rake-compiler/sources/ && \
    tar czf /usr/local/rake-compiler/sources/ruby-4.1.0-preview2.tar.gz ruby-4.1.0-preview2 && \
    chown rubyuser /usr/local/rake-compiler -R && \
    rm -rf /root/ruby-4.1.0-preview2 /tmp/patches2

COPY add-ruby-4.1.sh /usr/local/bin/add-ruby-4.1.sh
RUN chmod +x /usr/local/bin/add-ruby-4.1.sh

USER rubyuser
RUN /usr/local/bin/add-ruby-4.1.sh "$DOCK_PLATFORM"

# The 4.1 cross-ruby is built; ruby-compiler builds 3.2-4.1 by default.
ENV RUBY_CC_VERSION=4.1.0:4.0.7:3.4.11:3.3.12:3.2.11

USER root
