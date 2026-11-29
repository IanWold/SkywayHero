-- 0002: redesign kinds of places
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).

-- Six kinds of places, the ones Discover offers. A kind is stored as the word the
-- address uses (/places?category=restaurants), so the search can take a kind or a
-- category in the same parameter. Food splits into restaurants and cafes.
alter table data.categories drop constraint categories_kind_check;
update data.categories set kind = case
    when kind = 'food' and slug = 'coffee-bakery' then 'cafes'
    when kind = 'food' then 'restaurants'
    when kind = 'shop' then 'shops'
    when kind = 'service' then 'services'
    else kind
  end;
alter table data.categories add constraint categories_kind_check
  check (kind in ('restaurants', 'cafes', 'landmarks', 'shops', 'services', 'hotels'));

-- The redesign removes some functions and changes the parameters of others.
-- scripts/migrate.sh re-creates functions but never drops them, and a function
-- re-created with different parameters is a second function beside the old one,
-- so the old ones go here.
drop function if exists internal.navlinks(text);
drop function if exists internal.page(text, text, text);
drop function if exists internal.respond(text, text, text);
drop function if exists internal.place_card(text, text, text, text, smallint, numeric, int, int);
drop function if exists internal.category_options(text, text);
drop function if exists api.buildings();
