# Caddy with the Mercure module, plus the site config and static files.
# Build context: the repository root (docker-compose.yml, Railway: RAILWAY_DOCKERFILE_PATH=caddy/Dockerfile).
# docker-compose.yml also bind-mounts ./caddy and ./static over these in development.
FROM dunglas/mercure:v1.1.6

COPY caddy/Caddyfile /etc/caddy/Caddyfile
COPY caddy/routing/ /etc/caddy/routing/
COPY static/ /srv/static/

CMD ["caddy", "run", "--config", "/etc/caddy/Caddyfile", "--adapter", "caddyfile"]
