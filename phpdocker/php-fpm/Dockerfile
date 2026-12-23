FROM composer:2.11.2@sha256:cd3a90dc5624c59a2f9ddf80dad08569f06416db31de519024f249d63bca554b AS composer
FROM php:8.3.36-fpm-trixie@sha256:03af352853b05e35ee15ab898a2755532573684c7d1120b246dbd4e3c90f5007

WORKDIR /var/www
RUN apt-get update \
	&& apt-get install -y --no-install-recommends \
		supervisor cron mc procps unrar-free zstd git openssl default-mysql-client \
		libmemcached-dev zlib1g-dev libzip-dev zip unzip libssl-dev libfreetype6-dev \
		libjpeg62-turbo-dev libpng-dev libicu-dev libmagickwand-dev util-linux \
	&& docker-php-ext-install -j2 zip mysqli gd pdo_mysql intl \
	&& pecl install memcached-3.2.0 \
	&& pecl install imagick-3.8.1 \
	&& pecl install mongodb-2.5.7 \
	&& docker-php-ext-enable memcached imagick mongodb \
	&& rm -rf /var/lib/apt/lists/* /tmp/pear

COPY --from=composer /usr/bin/composer /usr/local/bin/composer
