-- Reading private.secrets (filled from the environment by scripts/initdb.sh).
-- Only security definer functions can call this: the web roles have no access to
-- schema private.

create or replace function private.secret(n text) returns text
language sql stable as $$
    select value from private.secrets where name = n
$$;
