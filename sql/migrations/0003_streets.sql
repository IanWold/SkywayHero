-- 0003: streets
--
-- Runs once, inside the same transaction as the rest of the deploy. Tables,
-- columns, indexes, data fixes go here. Functions, views, policies and grants
-- go in their files under sql/ and are re-run on every migrate (views and
-- policies are dropped before this runs, so any column can change).

-- Streets, drawn under the skyways on the map to help people find their way. A
-- street is a straight line between two ends; one that bends or changes name is
-- several rows. Names are as people say them ('S 7th St', 'Nicollet Mall').
create table data.streets (
  id     bigint generated always as identity primary key,
  name   text not null check (length(name) between 1 and 60),
  a_lat  double precision not null,
  a_lon  double precision not null,
  b_lat  double precision not null,
  b_lon  double precision not null
);
