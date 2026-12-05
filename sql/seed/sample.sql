-- SAMPLE DATA for development. scripts/initdb.sh loads it into a new database
-- unless SEED=false.
--
-- Buildings: real downtown Minneapolis buildings, placed on an approximate
-- street grid (coordinates are not surveyed). Skyway links: a sketch of
-- neighbouring blocks, and the tunnel from the Federal Courthouse to the Haaf
-- garage, which City Hall and the Grain Exchange open onto at junctions. Replace
-- both with surveyed data before relying on routes. Businesses and people: fictional.
--
-- Demo accounts (password: skyway-demo): Alice (admin), Bob, Carol and Dave, who
-- also sign in as alice@example.com and so on.

-- Grid position -> coordinates. u counts avenues from Hennepin (Nicollet = 1,
-- Marquette = 2, 2nd Ave S = 3, 3rd Ave S = 4); v is the street number.
-- A block's centre is at (u + 0.5, v + 0.5). IDS Center anchors the grid.
create function pg_temp.lat(u numeric, v numeric) returns float8
language sql immutable as $$ select 44.97590 + (u - 1.5) * -0.00067 + (v - 7.5) * -0.00088 $$;
create function pg_temp.lon(u numeric, v numeric) returns float8
language sql immutable as $$ select -93.27220 + (u - 1.5) * 0.00135 + (v - 7.5) * -0.00087 $$;

insert into data.buildings (slug, name, short_name, address, lat, lon, description)
select slug, name, short_name, address, pg_temp.lat(u, v), pg_temp.lon(u, v), description
  from (values
    ('ids-center', 'IDS Center', 'IDS', '80 S 8th St', 1.5, 7.5, 'Tallest building in the city; the Crystal Court is the skyway''s hub.'),
    ('city-center', 'City Center', 'City Center', '33 S 6th St', 0.5, 6.5, null),
    ('gaviidae-common', 'Gaviidae Common', 'Gaviidae', '651 Nicollet Mall', 1.5, 6.5, null),
    ('wells-fargo-center', 'Wells Fargo Center', 'Wells Fargo', '90 S 7th St', 2.5, 6.5, null),
    ('capella-tower', 'Capella Tower', 'Capella', '225 S 6th St', 3.5, 6.5, null),
    ('daytons-project', 'The Dayton''s Project', 'Dayton''s', '700 Nicollet Mall', 0.5, 7.5, null),
    ('baker-center', 'Baker Center', 'Baker', '733 Marquette Ave', 2.5, 7.5, null),
    ('ameriprise-center', 'Ameriprise Financial Center', 'Ameriprise', '707 2nd Ave S', 3.5, 7.5, null),
    ('us-bancorp-center', 'U.S. Bancorp Center', 'US Bancorp', '800 Nicollet Mall', 0.5, 8.5, null),
    ('medical-arts', 'Medical Arts Building', 'Medical Arts', '825 Nicollet Mall', 1.5, 8.5, null),
    ('rand-tower', 'Rand Tower', 'Rand', '527 Marquette Ave', 2.5, 5.5, null),
    ('pillsbury-center', 'Pillsbury Center', 'Pillsbury', '200 S 6th St', 3.5, 5.5, null),
    ('government-center', 'Hennepin County Government Center', 'Gov Center', '300 S 6th St', 4.5, 5.5, null),
    ('city-hall', 'Minneapolis City Hall', 'City Hall', '350 S 5th St', 4.5, 4.5, null),
    ('federal-courthouse', 'United States Courthouse and Federal Building', 'Federal Courthouse', '300 S 4th St', 4.5, 3.5, null),
    ('grain-exchange', 'Grain Exchange', null, '400 S 4th St', 5.25, 3.25, null),
    ('jerry-haaf-memorial-garage', 'Jerry Haaf Memorial Garage', 'Haaf Garage', null, 5.75, 3.75, null)
  ) v(slug, name, short_name, address, u, v, description);

-- Junctions: where City Hall's tunnel and the Grain Exchange's door meet the
-- tunnel from the Federal Courthouse to the Haaf garage.
insert into data.junctions (slug, lat, lon)
select slug, pg_temp.lat(u, v), pg_temp.lon(u, v)
  from (values
    ('city-hall-junction', 4.5, 3.75),
    ('grain-exchange-junction', 5.25, 3.75)
  ) v(slug, u, v);

-- Skyway hours (sample). dow: 0 = Sunday.
insert into data.building_hours (building_id, dow, opens, closes)
select b.id, d.dow, h.opens, h.closes
  from data.buildings b
  cross join lateral (values
    -- civic buildings: weekdays only
    (case when b.slug in ('government-center', 'city-hall', 'federal-courthouse') then 'civic'
          when b.slug in ('ids-center', 'gaviidae-common', 'city-center', 'daytons-project') then 'retail'
          else 'office' end)) k(kind)
  cross join lateral (select generate_series(0, 6) as dow) d
  cross join lateral (
    select * from (values
      ('civic',  1, 5, time '06:30', time '18:00'),
      ('office', 1, 5, time '06:30', time '21:00'),
      ('office', 6, 6, time '09:30', time '17:00'),
      ('retail', 1, 5, time '06:30', time '22:00'),
      ('retail', 6, 6, time '09:30', time '20:00'),
      ('retail', 0, 0, time '12:00', time '18:00')
    ) r(kind, from_dow, to_dow, opens, closes)
    where r.kind = k.kind and d.dow between r.from_dow and r.to_dow
  ) h;

-- A link's ends are buildings or junctions.
create function pg_temp.link(a text, b text, crossing text) returns void
language sql as $$
  insert into data.skyway_links (a_id, b_id, crossing)
  select x.id, y.id, crossing
    from data.skyway_spots x, data.skyway_spots y
   where x.slug = a and y.slug = b
$$;

select pg_temp.link('city-center',        'gaviidae-common',    'over Nicollet Mall');
select pg_temp.link('gaviidae-common',    'wells-fargo-center', 'over Marquette Ave');
select pg_temp.link('wells-fargo-center', 'capella-tower',      'over 2nd Ave S');
select pg_temp.link('daytons-project',    'ids-center',         'over Nicollet Mall');
select pg_temp.link('ids-center',         'baker-center',       'over Marquette Ave');
select pg_temp.link('baker-center',       'ameriprise-center',  'over 2nd Ave S');
select pg_temp.link('city-center',        'daytons-project',    'over S 7th St');
select pg_temp.link('gaviidae-common',    'ids-center',         'over S 7th St');
select pg_temp.link('wells-fargo-center', 'baker-center',       'over S 7th St');
select pg_temp.link('capella-tower',      'ameriprise-center',  'over S 7th St');
select pg_temp.link('daytons-project',    'us-bancorp-center',  'over S 8th St');
select pg_temp.link('ids-center',         'medical-arts',       'over S 8th St');
select pg_temp.link('us-bancorp-center',  'medical-arts',       'over Nicollet Mall');
select pg_temp.link('rand-tower',         'wells-fargo-center', 'over S 6th St');
select pg_temp.link('rand-tower',         'pillsbury-center',   'over 2nd Ave S');
select pg_temp.link('pillsbury-center',   'capella-tower',      'over S 6th St');
select pg_temp.link('pillsbury-center',   'government-center',  'over 3rd Ave S');
select pg_temp.link('government-center',  'city-hall',          'the tunnel under S 5th St');
-- The tunnel from the Federal Courthouse to the Haaf garage. Null: a door straight
-- onto the tunnel, with nothing to cross.
select pg_temp.link('federal-courthouse',      'city-hall-junction',         null);
select pg_temp.link('city-hall',               'city-hall-junction',         'the tunnel under S 4th St');
select pg_temp.link('city-hall-junction',      'grain-exchange-junction',    'the tunnel under 4th Ave S');
select pg_temp.link('grain-exchange',          'grain-exchange-junction',    null);
select pg_temp.link('grain-exchange-junction', 'jerry-haaf-memorial-garage', 'the tunnel under the alley');

-- Streets on the same approximate grid: avenues from 4th Ave N (u = -4) to Chicago
-- Ave (u = 9), each from 1st St to 12th St, and streets 1st to 12th, split at
-- Hennepin into N and S. (Washington Ave would be between 2nd and 3rd St, and the
-- grid has no room for it.)
insert into data.streets (name, a_lat, a_lon, b_lat, b_lon)
select name, pg_temp.lat(u, 1), pg_temp.lon(u, 1), pg_temp.lat(u, 12), pg_temp.lon(u, 12)
  from (values (-4, '4th Ave N'), (-3, '3rd Ave N'), (-2, '2nd Ave N'), (-1, '1st Ave N'), (0, 'Hennepin Ave'),
               (1, 'Nicollet Mall'), (2, 'Marquette Ave'), (3, '2nd Ave S'), (4, '3rd Ave S'), (5, '4th Ave S'),
               (6, '5th Ave S'), (7, 'Portland Ave'), (8, 'Park Ave'), (9, 'Chicago Ave')) a(u, name)
union all
select format('%s %s%s St', side, v, case when v in (1, 2, 3) then (array['st', 'nd', 'rd'])[v] else 'th' end),
       pg_temp.lat(u0, v), pg_temp.lon(u0, v), pg_temp.lat(u1, v), pg_temp.lon(u1, v)
  from generate_series(1, 12) v,
       (values ('N', -4, 0), ('S', 0, 9)) h(side, u0, u1);

insert into data.categories (slug, name, kind) values
  ('american', 'American', 'restaurants'),
  ('asian', 'Asian', 'restaurants'),
  ('coffee-bakery', 'Coffee & bakery', 'cafes'),
  ('indian', 'Indian', 'restaurants'),
  ('mediterranean', 'Mediterranean', 'restaurants'),
  ('mexican', 'Mexican', 'restaurants'),
  ('pizza', 'Pizza', 'restaurants'),
  ('salads-bowls', 'Salads & bowls', 'restaurants'),
  ('sandwiches', 'Sandwiches & deli', 'restaurants'),
  ('soup', 'Soup', 'restaurants'),
  ('sushi', 'Sushi', 'restaurants'),
  ('pharmacy', 'Pharmacy', 'shops'),
  ('convenience', 'Convenience', 'shops'),
  ('barber-salon', 'Barber & salon', 'services'),
  ('shoe-repair', 'Shoe repair', 'services'),
  ('dry-cleaning', 'Dry cleaning', 'services'),
  ('shipping', 'Shipping & print', 'services'),
  ('fitness', 'Fitness', 'services'),
  ('landmark', 'Landmark', 'landmarks'),
  ('hotel', 'Hotel', 'hotels');

-- Places. The businesses are fictional; the landmarks are real. No hotels yet.
insert into data.businesses (slug, name, building_id, category_id, price, tags, description, hours_note, diets)
select v.slug, v.name, b.id, c.id, v.price, v.tags, v.description, v.hours, v.diets::text[]
  from (values
    ('second-floor-pho', 'Second Floor Pho', 'gaviidae-common', 'asian', 1, 'pho, noodles, banh mi, soup, vietnamese',
       'Big bowls of pho and banh mi, fast enough for a 30-minute lunch.', 'Mon-Fri 10:30am-3pm', '{gluten_free}'),
    ('skyline-sandwich', 'Skyline Sandwich Co.', 'ids-center', 'sandwiches', 1, 'sandwiches, deli, soup, salad',
       'Made-to-order sandwiches and a soup of the day.', 'Mon-Fri 7am-3pm', '{vegetarian}'),
    ('crosswalk-tacos', 'Crosswalk Tacos', 'baker-center', 'mexican', 1, 'tacos, burritos, bowls, vegetarian',
       'Street-style tacos and burrito bowls.', 'Mon-Fri 10:30am-2:30pm', '{vegetarian,gluten_free}'),
    ('marquette-greens', 'Marquette Greens', 'wells-fargo-center', 'salads-bowls', 2, 'salad, grain bowls, vegan, gluten free',
       'Chopped salads and warm grain bowls.', 'Mon-Fri 10:30am-3pm', '{vegan,gluten_free}'),
    ('prairie-burger', 'Prairie Burger Bar', 'city-center', 'american', 2, 'burgers, fries, shakes',
       'Smash burgers and crinkle fries.', 'Mon-Sat 11am-8pm', '{}'),
    ('nicollet-noodle', 'Nicollet Noodle House', 'daytons-project', 'asian', 2, 'noodles, dumplings, ramen, chinese',
       'Hand-pulled noodles and dumplings.', 'Mon-Fri 11am-7pm', '{vegetarian}'),
    ('level-two-pizza', 'Level Two Pizza', 'us-bancorp-center', 'pizza', 1, 'pizza by the slice, salad',
       'Pizza by the slice, ready when you walk up.', 'Mon-Fri 10:30am-3pm', '{vegetarian}'),
    ('cedar-and-sumac', 'Cedar & Sumac', 'capella-tower', 'mediterranean', 2, 'falafel, shawarma, hummus, vegetarian',
       'Falafel, shawarma plates and fresh pita.', 'Mon-Fri 10:30am-3pm', '{vegan,halal}'),
    ('lakes-curry', 'Lakes Curry Kitchen', 'ameriprise-center', 'indian', 2, 'curry, biryani, tikka, vegetarian',
       'Rotating curries over rice, with a vegetarian option every day.', 'Mon-Fri 11am-2:30pm', '{vegetarian,halal,gluten_free}'),
    ('skyway-sushi', 'Skyway Sushi Bar', 'medical-arts', 'sushi', 3, 'sushi, poke, japanese',
       'Rolls, poke bowls and bento boxes.', 'Mon-Fri 11am-3pm', '{gluten_free}'),
    ('gopher-state-soup', 'Gopher State Soup', 'rand-tower', 'soup', 1, 'soup, chili, bread bowls',
       'Six soups a day, two of them vegan.', 'Mon-Fri 10:30am-2pm', '{vegan}'),
    ('bean-and-bridge', 'Bean & Bridge Coffee', 'ids-center', 'coffee-bakery', 1, 'coffee, espresso, pastries, breakfast',
       'Espresso and pastries in the middle of everything.', 'Mon-Fri 6:30am-4pm, Sat 9am-2pm', '{vegetarian}'),
    ('daily-rise', 'Daily Rise Bakery', 'pillsbury-center', 'coffee-bakery', 1, 'bakery, croissants, coffee, breakfast',
       'Croissants, scones and a short coffee menu.', 'Mon-Fri 6:30am-2pm', '{vegetarian}'),
    ('civic-cafe', 'Civic Center Cafe', 'government-center', 'american', 1, 'cafeteria, breakfast, grill, salad bar',
       'Cafeteria with a grill and a salad bar.', 'Mon-Fri 7am-2pm', '{vegetarian}'),
    ('riverfront-ramen', 'Riverfront Ramen', 'capella-tower', 'asian', 2, 'ramen, noodles, japanese, gyoza',
       'Tonkotsu and miso ramen, gyoza on the side.', 'Mon-Fri 11am-3pm', '{}'),
    ('big-sky-bowls', 'Big Sky Bowls', 'daytons-project', 'salads-bowls', 2, 'bowls, rice, salad, protein',
       'Build-your-own rice and salad bowls.', 'Mon-Fri 10:30am-3pm', '{vegan,gluten_free}'),
    ('twin-spoon-diner', 'Twin Spoon Diner', 'baker-center', 'american', 1, 'diner, breakfast, burgers, pie',
       'Breakfast all day and pie by the slice.', 'Mon-Fri 6:30am-2pm', '{vegetarian}'),
    ('skyway-pharmacy', 'Skyway Pharmacy', 'gaviidae-common', 'pharmacy', null, 'pharmacy, prescriptions, cold medicine',
       null, 'Mon-Fri 8am-6pm', '{}'),
    ('sharp-line-barbers', 'Sharp Line Barbers', 'baker-center', 'barber-salon', 2, 'haircut, barber, shave',
       null, 'Mon-Fri 7am-6pm, walk-ins welcome', '{}'),
    ('heel-to-toe', 'Heel to Toe Shoe Repair', 'wells-fargo-center', 'shoe-repair', null, 'shoe repair, shine, keys',
       null, 'Mon-Fri 8am-5pm', '{}'),
    ('corner-convenience', 'Corner Convenience', 'city-center', 'convenience', 1, 'snacks, drinks, gum, phone chargers',
       null, 'Mon-Sat 7am-7pm', '{}'),
    ('pressed-cleaners', 'Pressed Dry Cleaning', 'capella-tower', 'dry-cleaning', null, 'dry cleaning, alterations, tailor',
       null, 'Mon-Fri 7am-6pm', '{}'),
    ('ship-shape', 'Ship Shape Postal', 'ameriprise-center', 'shipping', null, 'shipping, printing, stamps, notary',
       null, 'Mon-Fri 8am-5:30pm', '{}'),
    ('level-up-fitness', 'Level Up Fitness', 'us-bancorp-center', 'fitness', 2, 'gym, classes, spin, yoga',
       null, 'Mon-Fri 5:30am-8pm', '{}'),
    ('crystal-court', 'Crystal Court', 'ids-center', 'landmark', null, 'atrium, glass roof, meeting point',
       'The glass-roofed atrium at the heart of IDS Center, where skyways from four directions meet.', null, '{}'),
    ('city-hall-rotunda', 'City Hall rotunda', 'city-hall', 'landmark', null, 'father of waters, statue, historic',
       'City Hall''s rotunda, home of the Father of Waters statue.', 'Mon-Fri 6:30am-6pm', '{}')
  ) v(slug, name, building, category, price, tags, description, hours, diets)
  join data.buildings b on b.slug = v.building
  join data.categories c on c.slug = v.category;

-- Demo people (password: skyway-demo). Carol is vegetarian.
insert into data.users (username, pw_hash, home_building_id, is_admin, diets)
select v.name, crypt('skyway-demo', gen_salt('bf', 10)), b.id, v.admin, v.diets::text[]
  from (values
    ('Alice', 'ids-center', true, '{}'),
    ('Bob', 'capella-tower', false, '{}'),
    ('Carol', 'us-bancorp-center', false, '{vegetarian}'),
    ('Dave', null, false, '{}')
  ) v(name, home, admin, diets)
  left join data.buildings b on b.slug = v.home;

insert into data.user_emails (email, user_id, is_primary)
select lower(u.username) || '@example.com', u.id, true
  from data.users u;

insert into data.reviews (business_id, user_id, rating, body, created_at, updated_at)
select b.id, e.user_id, v.rating, v.body, now() - v.ago, now() - v.ago
  from (values
    ('second-floor-pho', 'alice@example.com', 5, 'Fastest pho downtown. Get the brisket.', interval '20 days'),
    ('second-floor-pho', 'bob@example.com', 4, 'Line moves quick even at noon.', interval '12 days'),
    ('crosswalk-tacos', 'carol@example.com', 4, 'Al pastor is the move.', interval '9 days'),
    ('crosswalk-tacos', 'alice@example.com', 3, null, interval '30 days'),
    ('marquette-greens', 'bob@example.com', 4, 'Big portions for a salad place.', interval '5 days'),
    ('cedar-and-sumac', 'bob@example.com', 5, 'Shawarma plate keeps me full until dinner.', interval '3 days'),
    ('cedar-and-sumac', 'carol@example.com', 4, null, interval '15 days'),
    ('level-two-pizza', 'carol@example.com', 3, 'Fine for a quick slice.', interval '2 days'),
    ('nicollet-noodle', 'alice@example.com', 5, 'The dumplings are worth the walk.', interval '7 days'),
    ('lakes-curry', 'bob@example.com', 4, 'Good vegetarian option every day.', interval '11 days'),
    ('skyway-sushi', 'carol@example.com', 4, 'Pricey but the poke is great.', interval '6 days'),
    ('bean-and-bridge', 'alice@example.com', 4, 'Best espresso in the skyway.', interval '1 day'),
    ('riverfront-ramen', 'bob@example.com', 5, null, interval '8 days')
  ) v(place, email, rating, body, ago)
  join data.businesses b on b.slug = v.place
  join data.user_emails e on e.email = v.email;

refresh materialized view data.business_ratings;

-- A demo lunch plan, built from events like the app does: /lunch/teamlunch
do $$
declare
  pid   bigint := nextval('data.lunch_plan_ids');
  s     text := 'lunch:' || pid;
  alice bigint := (select user_id from data.user_emails where email = 'alice@example.com');
  bob   bigint := (select user_id from data.user_emails where email = 'bob@example.com');
  carol bigint := (select user_id from data.user_emails where email = 'carol@example.com');
  day   date := (select d::date from generate_series(current_date + 1, current_date + 7, interval '1 day') d
                  where extract(isodow from d) < 6 order by d limit 1);
begin
  insert into data.events (stream, type, payload, actor, at) values
    (s, 'PlanCreated', jsonb_build_object('code', 'teamlunch', 'title', 'Team lunch', 'owner_id', alice,
        'lunch_at', (day + time '11:45') at time zone 'America/Chicago', 'max_walk_minutes', 10),
        alice::text, now() - interval '50 minutes'),
    (s, 'ParticipantJoined', jsonb_build_object('user_id', alice,
        'start_building_id', (select id from data.buildings where slug = 'ids-center')),
        alice::text, now() - interval '50 minutes'),
    (s, 'ParticipantJoined', jsonb_build_object('user_id', bob,
        'start_building_id', (select id from data.buildings where slug = 'capella-tower')),
        bob::text, now() - interval '40 minutes'),
    (s, 'ParticipantJoined', jsonb_build_object('user_id', carol,
        'start_building_id', (select id from data.buildings where slug = 'us-bancorp-center')),
        carol::text, now() - interval '30 minutes'),
    (s, 'VoteCast', jsonb_build_object('user_id', bob,
        'business_id', (select id from data.businesses where slug = 'cedar-and-sumac')),
        bob::text, now() - interval '25 minutes'),
    (s, 'VoteCast', jsonb_build_object('user_id', carol,
        'business_id', (select id from data.businesses where slug = 'second-floor-pho')),
        carol::text, now() - interval '20 minutes'),
    (s, 'VoteCast', jsonb_build_object('user_id', alice,
        'business_id', (select id from data.businesses where slug = 'second-floor-pho')),
        alice::text, now() - interval '10 minutes');
end $$;
