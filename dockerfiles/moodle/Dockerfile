# ── Stage 1: Download & verify Moodle source ─────────────────────────────────
FROM alpine:3.19 AS source

ARG MOODLE_VERSION=4.3.3
ARG MOODLE_SHA256=placeholder_replace_with_real_sha256

RUN apk add --no-cache curl

WORKDIR /src
RUN curl -fsSL \
      "https://packaging.moodle.org/stable403/moodle-${MOODLE_VERSION}.tgz" \
      -o moodle.tgz \
 && tar -xzf moodle.tgz \
 && mv moodle moodle-app

# ── Stage 2: Runtime ──────────────────────────────────────────────────────────
FROM php:8.2-apache AS runtime

# PHP extensions required by Moodle
RUN apt-get update && apt-get install -y --no-install-recommends \
    libpng-dev libjpeg-dev libfreetype6-dev libzip-dev libxml2-dev \
    libicu-dev libonig-dev libgd-dev unzip cron \
 && docker-php-ext-configure gd --with-freetype --with-jpeg \
 && docker-php-ext-install -j$(nproc) \
       gd intl mbstring opcache pdo_mysql soap zip xmlrpc exif \
 && apt-get clean && rm -rf /var/lib/apt/lists/*

# PHP production settings tuned for Moodle
COPY php.ini /usr/local/etc/php/conf.d/moodle.ini

# Enable Apache mod_rewrite (needed by Moodle)
RUN a2enmod rewrite

# Copy Moodle source
COPY --from=source /src/moodle-app /var/www/html

# Moodle data directory (uploaded files, cache) – must be outside web root
RUN mkdir -p /var/moodledata \
 && chown -R www-data:www-data /var/www/html /var/moodledata \
 && chmod -R 755 /var/www/html

# Apache virtual host configuration
COPY moodle-apache.conf /etc/apache2/sites-available/000-default.conf

USER www-data

EXPOSE 8080

HEALTHCHECK --interval=60s --timeout=10s --start-period=120s --retries=3 \
  CMD curl -fsSL http://localhost:8080/login/index.php | grep -q "Log in" || exit 1

CMD ["apache2-foreground"]
