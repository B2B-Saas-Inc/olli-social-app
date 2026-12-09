# syntax=docker/dockerfile:1
# Multi-stage Dockerfile for olli-social-api

# Stage 1: Build
FROM ruby:3.4.1-slim AS builder

RUN apt-get update -qq && \
apt-get install --no-install-recommends -y \
build-essential \
libpq-dev \
git \
pkg-config \
libvips-dev && \
rm -rf /var/lib/apt/lists /var/cache/apt/archives

WORKDIR /app

COPY Gemfile Gemfile.lock ./
RUN bundle config set --local deployment true && \
bundle config set --local without "development test" && \
bundle install --jobs 4 --retry 3 && \
rm -rf ~/.bundle/ "${BUNDLE_PATH}"/ruby/*/cache

COPY . .
RUN bundle exec bootsnap precompile --gemfile app/ lib/

# Stage 2: Runtime
FROM ruby:3.4.1-slim AS runtime

RUN apt-get update -qq && \
apt-get install --no-install-recommends -y \
libpq5 \
libvips42 \
ffmpeg \
curl && \
rm -rf /var/lib/apt/lists /var/cache/apt/archives

RUN groupadd --system --gid 1000 rails && \
useradd rails --uid 1000 --gid 1000 --create-home --shell /bin/bash

WORKDIR /app

COPY --from=builder /usr/local/bundle /usr/local/bundle
COPY --from=builder /app /app

ENV RAILS_ENV=production \
RUBY_YJIT_ENABLE=1 \
RAILS_LOG_TO_STDOUT=true \
RAILS_SERVE_STATIC_FILES=false \
BUNDLE_DEPLOYMENT=1 \
BUNDLE_WITHOUT="development:test"

RUN mkdir -p tmp/pids tmp/cache tmp/sockets log storage && \
chown -R rails:rails tmp log storage db

USER rails:rails

EXPOSE 3000

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
CMD curl -f http://localhost:3000/up || exit 1

CMD ["bundle", "exec", "puma", "-C", "config/puma.rb"]
