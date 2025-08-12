select * 
from dbo.netflix_data

--defining primary key
ALTER TABLE dbo.netflix_data
ALTER COLUMN show_id varchar(50) NOT NULL;
ALTER TABLE dbo.netflix_data
ADD PRIMARY KEY (show_id);

--Data Cleaning

--Handling foreign characters (added varchar to display in different languages)
--Remove duplicates
---checking duplicacy in title
select * 
from dbo.netflix_data
where title in (
select title
from dbo.netflix_data 
group by title
having count(*) > 1 
)
order by title
---checking duplicate based on type and title
select * 
from dbo.netflix_data
where concat(title, type) in (
select concat(title,type)
from dbo.netflix_data 
group by title,type
having count(*) > 1 
)
order by title

----deleting the duplicate rows
with dup as (select *,
row_number() over (partition by title, type order by show_id) as rn
from dbo.netflix_data )
--select * from dup
--where rn = 1

delete from dup
where rn > 1

--New table for listed_in,director, country,cast

---splitting the value in column director with separator ,
select show_id, value as director
from dbo.netflix_data
cross apply string_split(director,',')

---now adding these values in different table
select show_id, trim(value) as director
into split_directors
from dbo.netflix_data
cross apply string_split(director,',')

select * from split_directors

---similarily for country, cast and listed_in
select show_id, trim(value) as country
into split_country
from dbo.netflix_data
cross apply string_split(country,',')

select * from split_country

select show_id, trim(value) as cast
into split_cast
from dbo.netflix_data
cross apply string_split(cast,',')

select * from split_cast

select show_id, trim(value) as genre
into split_genre
from dbo.netflix_data
cross apply string_split(listed_in,',')

select * from split_genre

--data type conversions for date added 
UPDATE netflix_data
set date_added = CAST(date_added as date)

--populate missing values in country,duration columns
---country
select show_id, country
from netflix_data
where country is null

---need to add these rows in split_country table as string_split ignore nulls
---getting all directors & country in which they directed atleast 1 movie/tv show to map with null
select director, country
from split_directors as d inner join
split_country as c on d.show_id = c.show_id
group by director, country

----inserting these values in split_country
insert into split_country
select show_id, map.country
from netflix_data as nd
inner join(
select director, country
from split_directors as d 
inner join
split_country as c on d.show_id = c.show_id
group by director, country
) as map on nd.director = map.director
where nd.country is null

----duration
select *
from netflix_data
where duration is null

UPDATE netflix_data
SET duration = rating
where duration is null

--drop columns director , listed_in,country,cast
--populate rest of the nulls as not_available
----creating the final clean table to perform analysis
select show_id, type, title,case when date_added is null then 'NA' else date_added end as date_added, release_year,
case when rating is null then 'NA' else rating end as rating, duration, description
into netflix
from netflix_data

select * from netflix;

--Data Analysis
/*1  for each director count the no of movies and tv shows created by them in separate columns 
for directors who have created tv shows and movies both */
----solution 1
WITH mov as (
select director, count(distinct n.title) as movie_count
from netflix n 
inner join split_directors d on n.show_id = d.show_id where n.type = 'Movie' group by director ),
tv as (select director , count(distinct n.title) as tv_count
from netflix n 
inner join split_directors d on n.show_id = d.show_id where n.type = 'TV Show' group by director)
select distinct m.director, movie_count, tv_count
from mov m inner join tv t on m.director = t.director

-----soution 2
select d.director, 
count(distinct case when n.type = 'Movie' then d.show_id end ) as movie_count,
count(distinct case when n.type = 'TV Show' then d.show_id end ) as show_count
from netflix as n inner join
split_directors as d on n.show_id = d.show_id
group by d.director
HAVING count(distinct n.type ) > 1;

/*2 which country has highest number of comedy movies */

----With TOP
select top 1 c.country, count( distinct c.show_id) as no_movies
from split_genre as g
inner join netflix as n on  g.show_id = n.show_id and n.type = 'Movie'
inner join split_country as c on g.show_id = c.show_id
where g.genre = 'Comedies'
group by c.country
order by no_movies desc

----With CTE, row_number 
with coun_col as 
(
select c.country, count( distinct c.show_id) as no_movies
from split_genre as g
inner join netflix as n on  g.show_id = n.show_id and n.type = 'Movie'
inner join split_country as c on g.show_id = c.show_id
where g.genre = 'Comedies'
group by c.country
),
rank_col as (
select country, no_movies , 
ROW_NUMBER() over (order by no_movies desc) as rn
from coun_col
)
select country, no_movies
from rank_col
where rn = 1

/*3 for each year (as per date added to netflix), which director has maximum number of movies released*/
/*in case of tie order by director name in alphabetical order*/
with added as (
select d.director, YEAR(n.date_added) AS year_of_movie, count( distinct n.show_id) as no_movies
from netflix as n
inner join split_directors as d on n.show_id = d.show_id
where n.type = 'Movie'
group by d.director, YEAR(n.date_added)
---order by YEAR(n.date_added), no_movies desc
), 
rank_year as (
select *,
row_number() over (partition by year_of_movie order by no_movies desc, director) as rn
from added
)
select *
from rank_year
where rn = 1


/*4 what is average duration of movies in each genre*/

select g.genre, avg(cast(TRIM(trailing 'min' from duration) as int)) as avg_movie_duration
from netflix as n
inner join split_genre as g on n.show_id = g.show_id
where n.type = 'Movie'
group by g.genre;

/*5  find the list of directors who have created horror and comedy movies both.
-- display director names along with number of comedy and horror movies directed by them*/
-----solution 1
WITH horror as (
select d.director,
count(g.show_id) as horror_count
from 
netflix as n 
inner join 
split_directors as d on n.show_id = d.show_id
inner join
split_genre as g on n.show_id = g.show_id
where n.type = 'Movie'
and g.genre = 'Horror Movies' 
group by d.director),
comedy as (
select d.director,
count(g.show_id) as comedy_count
from 
netflix as n 
inner join 
split_directors as d on n.show_id = d.show_id
inner join
split_genre as g on n.show_id = g.show_id
where n.type = 'Movie'
and g.genre = 'Comedies'
group by d.director)
select h.director, horror_count, comedy_count
from horror as h 
inner join comedy as c on h.director = c.director

-----solution 2
select d.director, 
count(distinct case when g.genre = 'Horror Movies' then g.show_id end ) as movie_count,
count(distinct case when g.genre = 'Comedies' then g.show_id end ) as show_count
from 
netflix as n 
inner join 
split_directors as d on n.show_id = d.show_id
inner join
split_genre as g on n.show_id = g.show_id
where n.type = 'Movie'
and g.genre in ('Horror Movies' , 'Comedies')
group by d.director
HAVING count(distinct g.genre ) > 1;