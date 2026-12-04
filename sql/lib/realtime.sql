-- Real-time: publish "something changed" to the Mercure hub. Browsers on the
-- topic refetch their fragment over SSE (see api.lunch).

-- Where Postgres reaches the hub: http://caddy/... in docker compose; on Railway,
-- http://<caddy service>.railway.internal:8080/... (MERCURE_URL, see scripts/initdb.sh).
create or replace function internal.mercure_url() returns text
language sql stable security definer set search_path = '' as $$
    select coalesce(private.secret('mercure_url'), 'http://caddy/.well-known/mercure')
$$;

-- A short-lived publisher token for the Mercure hub (Mercure 1.x "modern mode":
-- an RFC 9068 access token with typ at+jwt, iss matching the Caddyfile's issuer
-- block, aud = the hub URL Postgres calls, and the topics in authorization_details).
create or replace function internal.mercure_token() returns text
language sql security definer set search_path = '' as $$
    select internal.jwt_sign(
        claims => jsonb_build_object(
            'iss', 'skywayhero-db',
            'sub', 'postgres',
            'client_id', 'postgres',
            'aud', internal.mercure_url(),
            'iat', extract(epoch from now())::int,
            'exp', extract(epoch from now() + interval '5 minutes')::int,
            'jti', 'urn:uuid:' || gen_random_uuid(),
            'authorization_details', jsonb_build_array(
                jsonb_build_object(
                    'type', 'https://mercure.rocks/authorization-detail',
                    'actions', jsonb_build_array('publish'),
                    'topics', jsonb_build_array(jsonb_build_object('match', '*'))
                )
            )
        ),
        secret => private.secret('mercure_key'),
        typ => 'at+jwt'
    )
$$;

-- net.http_post only sends JSON, but Mercure accepts publishes only as
-- application/x-www-form-urlencoded, so this inserts into pg_net's queue directly
-- (an internal table: re-check it when upgrading pg_net). net.wake() is required:
-- pg_net 0.20 only wakes its worker when asked, at commit.
create or replace function internal.publish(topic text, event text) returns void
language sql security definer set search_path = '' as $$
    insert into net.http_request_queue (method, url, headers, body, timeout_milliseconds)
    values (
        'POST',
        internal.mercure_url(),
        jsonb_build_object(
            'Authorization', 'Bearer ' || internal.mercure_token(),
            'Content-Type', 'application/x-www-form-urlencoded'
        ),
        convert_to(format('topic=%s&type=%s&data=1', internal.urlencode(topic), internal.urlencode(event)), 'UTF8'),
        2000
    );
    select net.wake();
$$;
