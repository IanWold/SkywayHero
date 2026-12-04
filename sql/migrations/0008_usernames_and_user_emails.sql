-- 0008: usernames and user emails
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).


-- Usernames: the name people see is unique, ignoring case, and made of letters,
-- digits, dots, dashes and underscores. An existing name keeps the characters that
-- fit; one that's then too short, or taken by an earlier account, gets its id added.
alter table data.users rename column display_name to username;
alter table data.users drop constraint users_display_name_check;

with cleaned as (
    select u.id, left(regexp_replace(u.username, '[^A-Za-z0-9._-]', '', 'g'), 20) as name
    from data.users u
),

renamed as (
    select
        c.id,
        case when length(c.name) >= 2 and row_number() over (partition by lower(c.name) order by c.id) = 1
            then c.name
            else coalesce(nullif(c.name, ''), 'user') || c.id
        end as username
    from cleaned c
)

update data.users u
set username = r.username
from renamed r
where r.id = u.id and r.username <> u.username;

alter table data.users add constraint users_username_check check (username ~ '^[A-Za-z0-9._-]{2,30}$');
create unique index users_username_key on data.users (lower(username));

-- Email addresses, several per account (a personal and a work address, say). You
-- sign in with any of them, and mail goes to your primary one.
create table data.user_emails (
    email text primary key check (email = lower(email) and email like '%_@_%'),
    user_id bigint not null references data.users on delete cascade,
    is_primary boolean not null default false,
    added_at timestamptz not null default now()
);

create index user_emails_user on data.user_emails (user_id);
create unique index user_emails_one_primary on data.user_emails (user_id) where is_primary;

insert into data.user_emails (email, user_id, is_primary, added_at)
select u.email, u.id, true, u.created_at
from data.users u;

alter table data.users drop column email;

-- Functions whose parameters changed (create or replace would fail), or that read the
-- old email column.
drop function if exists api.signup(text, text, text, text, text);
drop function if exists api.account_save(text, text);
drop function if exists internal.my_email();
