# Postgres 17 with the extensions the official image lacks, plus the app's SQL.
#   pg_net        (async HTTP from SQL: Mercure publishes, email API calls) - built from source
#   pg_cron       (scheduled jobs: outbox sender, read-model refresh, purges) - from the PGDG apt repo
#   plpgsql_check (checks plpgsql functions without running them; scripts/apply) - from the PGDG apt repo
# Build context: the repository root (docker-compose.yml, Railway: RAILWAY_DOCKERFILE_PATH=db/Dockerfile).

FROM postgres:17 AS build
ARG PG_NET_VERSION=v0.20.5
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        build-essential postgresql-server-dev-17 libcurl4-openssl-dev libicu-dev git ca-certificates; \
    git clone --depth 1 --branch "$PG_NET_VERSION" https://github.com/supabase/pg_net /src/pg_net; \
    make -C /src/pg_net; \
    make -C /src/pg_net install DESTDIR=/out

FROM postgres:17
RUN set -eux; \
    apt-get update; \
    # the curl runtime library is libcurl4 or libcurl4t64 depending on the Debian release
    curl_pkg="$(apt-cache pkgnames libcurl4 | grep -E '^libcurl4(t64)?$' | head -n1)"; \
    apt-get install -y --no-install-recommends postgresql-17-cron postgresql-17-plpgsql-check "$curl_pkg"; \
    rm -rf /var/lib/apt/lists/*
COPY --from=build /out/ /

# The app: sql/ is migrated on first start (initdb.sh) and on every start (db-start).
# docker-compose.yml also bind-mounts ./sql over /sql in development.
COPY sql/ /sql/
COPY scripts/initdb.sh /docker-entrypoint-initdb.d/initdb.sh
COPY scripts/migrate.sh /usr/local/bin/migrate
COPY scripts/db-start.sh /usr/local/bin/db-start

# cron.log_statement=off: pg_cron would log two lines for every job run (the outbox
# job runs every 10 s), burying everything else. Runs are still recorded in
# cron.job_run_details, and a job's error is still logged by its own session.
ENTRYPOINT ["db-start"]
CMD ["postgres", "-c", "shared_preload_libraries=pg_net,pg_cron,pg_stat_statements", "-c", "cron.database_name=postgres", "-c", "cron.log_statement=off"]
