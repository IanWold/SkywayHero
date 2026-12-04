-- Audit log: every insert, update and delete on the main tables, with who made it.

create or replace function internal.audit() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
    insert into data.audit_log (table_name, op, row_id, actor, old_row, new_row)
    values (
        tg_table_name,
        tg_op,
        coalesce(to_jsonb(new) ->> 'id', to_jsonb(old) ->> 'id')::bigint,
        internal.uid()::text,
        case when tg_op <> 'INSERT' then to_jsonb(old) - 'pw_hash' - 'search' end,
        case when tg_op <> 'DELETE' then to_jsonb(new) - 'pw_hash' - 'search' end
    );
    return null;
end $$;

do $$
declare
    t text;
begin
    foreach t in array array['buildings', 'junctions', 'skyway_links', 'categories', 'businesses', 'users', 'user_emails', 'reviews'] loop
        execute format('create or replace trigger %I after insert or update or delete on data.%I
                    for each row execute function internal.audit()', t || '_audit', t);
    end loop;
end $$;
