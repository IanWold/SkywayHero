-- Tokens, sessions, and facts about the current user.

create or replace function internal.b64url(data bytea) returns text
language sql immutable as $$
    select translate(encode(data, 'base64'), E'+/=\n', '-_')
$$;

-- HS256 JWT with pgcrypto, so the image doesn't need the pgjwt extension.
create or replace function internal.jwt_sign(claims jsonb, secret text, typ text default 'JWT') returns text
language sql immutable as $$
    select si || '.' || internal.b64url(public.hmac(si, secret, 'sha256'))
    from (
        select internal.b64url(convert_to(json_build_object('alg', 'HS256', 'typ', typ)::text, 'UTF8'))
            || '.' || internal.b64url(convert_to(claims::text, 'UTF8')) as si
    ) s
$$;

-- Unambiguous lowercase code for share links: no 0/o, 1/l/i.
create or replace function internal.random_code(n int default 10) returns text
language sql volatile as $$
    select string_agg(substr('abcdefghjkmnpqrstuvwxyz23456789', get_byte(r.b, i) % 31 + 1, 1), '' order by i)
    from (select public.gen_random_bytes(n) as b) r, generate_series(0, n - 1) i
$$;

-- Sign the session token and set the cookie (7 days, like the token).
create or replace function internal.start_session(user_id bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare
    tok text;
begin
    tok := internal.jwt_sign(
        claims => jsonb_build_object(
            'role', 'web_user',
            'sub', user_id::text,
            'exp', extract(epoch from now() + interval '7 days')::int
        ),
        secret => private.secret('jwt')
    );
    perform internal.add_header(
        name => 'Set-Cookie',
        value => format('jwt=%s; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=604800', tok)
    );
end $$;

create or replace function internal.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
    select coalesce((select u.is_admin from data.users u where u.id = internal.uid()), false)
$$;

create or replace function internal.my_email() returns text
language sql stable security definer set search_path = '' as $$
    select u.email from data.users u where u.id = internal.uid()
$$;

create or replace function internal.my_home() returns bigint
language sql stable as $$
    select u.home_building_id from data.users u where u.id = internal.uid()
$$;
