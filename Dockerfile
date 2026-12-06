FROM node:23-alpine AS node

FROM ruby:3.4.13-alpine3.23 AS builder

ARG PNPM_VERSION=10.2.0
ARG BUNDLER_VERSION=2.5.16
ARG RAILS_ENV=production
ARG BUNDLE_WITHOUT="development:test"

ENV RAILS_ENV=${RAILS_ENV}
ENV NODE_ENV=production
ENV BUNDLE_WITHOUT=${BUNDLE_WITHOUT}
ENV BUNDLE_PATH=/gems
ENV RAILS_SERVE_STATIC_FILES=true
ENV NODE_OPTIONS="--max-old-space-size=4096 --openssl-legacy-provider"
RUN set -eux; \
  for i in 1 2 3 4 5; do \
  apk update && \
  apk add --no-cache \
  build-base \
  git \
  tzdata \
  curl \
  xz \
  tar \
  openssl \
  postgresql-dev \
  postgresql-client \
  vips \
  imagemagick \
  libffi \
  libffi-dev \
  pkgconf \
  && break; \
  echo "apk falhou... retry $i/5"; \
  sleep 2; \
  done

RUN gem install bundler:${BUNDLER_VERSION}

COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=node /usr/local/lib/node_modules /usr/local/lib/node_modules

RUN ln -sf /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
  && ln -sf /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx \
  && npm install -g pnpm@${PNPM_VERSION}

WORKDIR /app

COPY Gemfile Gemfile.lock ./

RUN bundle config set --local force_ruby_platform true \
  && bundle config set --local path "${BUNDLE_PATH}" \
  && bundle config set --global retry 5 \
  && bundle config set --global timeout 30 \
  && if [ "$RAILS_ENV" = "production" ]; then bundle config set without "development test"; fi \
  && bundle install -j 4 -r 5

# DISABLED for now: local whisper transcription is off (see config/features.yml), and the
# whispercpp gem was removed from the Gemfile — no cmake/native compile, no model
# download here anymore. To re-enable:
#   1. Add back `gem 'whispercpp', '~> 1.3', require: false` to the Gemfile.
#   2. Add `cmake` back to the apk packages above, and `libstdc++`/`libgomp` to the
#      final stage's apk packages below.
#   3. Add back, right after `bundle install` above:
#      && bundle config set --local build.whispercpp "--enable-ggml-avx --enable-ggml-avx2 --enable-ggml-fma --enable-ggml-f16c --enable-ggml-bmi2 --enable-ggml-sse42"
#      (ggml's GGML_NATIVE auto-detect silently misses AVX2 under virtualized CPUs —
#      confirmed via objdump: falls back to scalar codegen, ~9x slower, without this.
#      Haswell-era (2013+) extensions, present on effectively every modern x86_64 server.)
#   4. Add back the model pre-bake:
#      RUN bundle exec ruby -r whisper -e "Whisper::Context.new(ENV.fetch('AUDIO_TRANSCRIPTION_MODEL', 'base'))"

COPY package.json pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile

COPY . .

RUN mkdir -p /app/log

FROM builder AS development

FROM builder AS production_builder

RUN SECRET_KEY_BASE=precompile_placeholder RAILS_LOG_TO_STDOUT=enabled bundle exec rails assets:precompile

RUN git rev-parse HEAD > /app/.git_sha || echo unknown > /app/.git_sha

RUN rm -rf node_modules tmp/cache spec .git .gitignore \
  && rm -rf /gems/ruby/*/cache/*.gem \
  && find /gems -type f \( -name "*.c" -o -name "*.o" \) -delete

FROM ruby:3.4.13-alpine3.23

ARG BUNDLER_VERSION=2.5.16
ARG RAILS_ENV=production
ARG BUNDLE_WITHOUT="development:test"

ENV RAILS_ENV=${RAILS_ENV}
ENV BUNDLE_WITHOUT=${BUNDLE_WITHOUT}
ENV BUNDLE_PATH=/gems
ENV EXECJS_RUNTIME=Disabled
ENV RAILS_SERVE_STATIC_FILES=true
ENV BUNDLE_FORCE_RUBY_PLATFORM=1

RUN set -eux; \
  for i in 1 2 3 4 5; do \
  apk update && \
  apk add --no-cache \
  tzdata \
  openssl \
  postgresql-client \
  vips \
  imagemagick \
  ffmpeg \
  libffi \
  && break; \
  echo "apk falhou... retry $i/5"; \
  sleep 2; \
  done \
  && gem install bundler:${BUNDLER_VERSION}

WORKDIR /app

COPY --from=production_builder /gems /gems
COPY --from=production_builder /app /app

RUN chmod +x docker/entrypoints/rails.sh

EXPOSE 3000
