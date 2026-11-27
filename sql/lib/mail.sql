-- Email: a transactional outbox drained by pg_cron (sql/jobs/schedule.sql).

create or replace function internal.email_html(heading text, body_html text, button_label text, button_url text)
returns text
language sql immutable as $$
  select format($html$<div style="font-family:system-ui,sans-serif;max-width:520px;margin:auto;color:#1b2430">
  <p style="font-weight:700;color:#0b6e4f;margin:0 0 16px">SkywayHero</p>
  <h1 style="font-size:20px;margin:0 0 12px">%s</h1>
  %s
  <p style="margin:24px 0"><a href="%s" style="background:#0b6e4f;color:#fff;padding:10px 16px;border-radius:8px;text-decoration:none">%s</a></p>
  <p style="color:#6b7684;font-size:13px">You're getting this because someone used this address on SkywayHero.</p>
</div>$html$, internal.h(heading), body_html, internal.h(button_url), internal.h(button_label))
$$;

-- Queue a message. Callers are security definer (web roles have no rights on the
-- outbox) and must escape user data in `html` with internal.h().
create or replace function internal.queue_mail(to_email text, subject text, html text) returns void
language sql security definer set search_path = '' as $$
  insert into data.outbox (to_email, subject, html) values (to_email, subject, html);
$$;

-- One HTTP request for one message. Mailpit in development, Resend in production
-- (set MAIL_PROVIDER=resend and RESEND_API_KEY in .env before creating the database).
create or replace function internal.mail_request(m data.outbox) returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  sender text := coalesce(private.secret('mail_from'), 'lunch@skywayhero.test');
begin
  if private.secret('mail_provider') = 'resend' then
    return net.http_post(
      url     := 'https://api.resend.com/emails',
      headers := jsonb_build_object(
        'Authorization', 'Bearer ' || private.secret('resend'),
        'Content-Type',  'application/json'),
      body    := jsonb_build_object(
        'from', 'SkywayHero <' || sender || '>',
        'to', jsonb_build_array(m.to_email),
        'subject', m.subject,
        'html', m.html),
      timeout_milliseconds := 5000);
  end if;

  return net.http_post(
    url     := 'http://mailpit:8025/api/v1/send',
    headers := jsonb_build_object('Content-Type', 'application/json'),
    body    := jsonb_build_object(
      'From', jsonb_build_object('Email', sender, 'Name', 'SkywayHero'),
      'To', jsonb_build_array(jsonb_build_object('Email', m.to_email)),
      'Subject', m.subject,
      'HTML', m.html),
    timeout_milliseconds := 5000);
end $$;

create or replace function internal.send_pending() returns void
language plpgsql security definer set search_path = '' as $$
declare
  m data.outbox;
begin
  -- 1. Mark successes
  update data.outbox o set sent_at = now()
    from net._http_response r
   where r.id = o.request_id and o.sent_at is null
     and r.status_code between 200 and 299;

  -- 2. Send new rows and retry failures (in-flight requests have no response yet)
  for m in
    select * from data.outbox o
     where o.sent_at is null and o.attempts < 5
       and (o.request_id is null or exists (
             select 1 from net._http_response r
              where r.id = o.request_id
                and (r.timed_out or r.status_code is null
                     or r.status_code not between 200 and 299)))
     for update skip locked
  loop
    update data.outbox set
      attempts   = attempts + 1,
      request_id = internal.mail_request(m)
    where id = m.id;
  end loop;
end $$;
