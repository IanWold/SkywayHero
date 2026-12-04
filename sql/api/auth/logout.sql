-- POST /rpc/logout  Clear the session cookie.

create or replace function api.logout() returns api."text/html"
language plpgsql as $$
begin
    perform internal.add_header('Set-Cookie', 'jwt=; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=0');
    perform internal.redirect('/');
    return '';
end $$;
