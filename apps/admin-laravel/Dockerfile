FROM docker.io/library/php:8.2-cli-alpine

RUN apk add --no-cache \
    bash \
    curl \
    git \
    libzip-dev \
    oniguruma-dev \
    unzip \
    wget \
    && docker-php-ext-install pdo pdo_mysql bcmath mbstring zip

COPY --from=docker.io/library/composer:2 /usr/bin/composer /usr/bin/composer

WORKDIR /var/www/html

COPY composer.json composer.lock ./
RUN composer install --no-dev --no-scripts --no-autoloader --prefer-dist --no-interaction

COPY . .
RUN composer dump-autoload --optimize --no-dev \
    && mkdir -p storage/framework/cache/data storage/framework/sessions storage/framework/views storage/logs bootstrap/cache \
    && chmod -R 775 storage bootstrap/cache

EXPOSE 3001

CMD ["sh", "-c", "if [ ! -f .env ]; then echo 'APP_KEY=' > .env; fi && if [ -z \"$APP_KEY\" ]; then php artisan key:generate --force; fi && cd public && PHP_CLI_SERVER_WORKERS=4 php -d variables_order=EGPCS -S 0.0.0.0:3001 ../vendor/laravel/framework/src/Illuminate/Foundation/resources/server.php"]
