// ============================================================
// Part 3 — Queries of different complexity
// ============================================================


// ------------------------------------------------------------
// Query 1
// Thriller movies with average rating > 4.0
// ------------------------------------------------------------

MATCH (m:Movie)-[:HAS_GENRE]->(:Genre {name: 'Thriller'})
MATCH (:User)-[r:RATED]->(m)
WITH
    m,
    avg(r.rating) AS avgRating,
    count(r) AS ratingCount
WHERE avgRating > 4.0
RETURN
    m.movieId AS movieId,
    m.title AS title,
    m.year AS year,
    round(avgRating, 3) AS avgRating,
    ratingCount
ORDER BY avgRating DESC, ratingCount DESC, title;


// ------------------------------------------------------------
// Query 2
// Users who rated more than 50 movies with rating 5
// ------------------------------------------------------------

MATCH (u:User)-[r:RATED]->(:Movie)
WHERE r.rating = 5
WITH
    u,
    count(r) AS fiveStarRatings
WHERE fiveStarRatings > 50
RETURN
    u.userId AS userId,
    u.gender AS gender,
    u.age AS age,
    u.occupation AS occupation,
    fiveStarRatings
ORDER BY fiveStarRatings DESC, userId;


// ------------------------------------------------------------
// Query 3
// Movies highly rated by both userId=1 and userId=2
// ------------------------------------------------------------

MATCH (u1:User {userId: 1})-[r1:RATED]->(m:Movie)
MATCH (u2:User {userId: 2})-[r2:RATED]->(m)
WHERE r1.rating >= 4
  AND r2.rating >= 4
RETURN
    m.movieId AS movieId,
    m.title AS title,
    m.year AS year,
    r1.rating AS user1Rating,
    r2.rating AS user2Rating
ORDER BY title;


// ------------------------------------------------------------
// Query 4
// Genres whose movies receive consistently high ratings
// ------------------------------------------------------------

MATCH (g:Genre)<-[:HAS_GENRE]-(m:Movie)<-[r:RATED]-(:User)
WITH
    g,
    avg(r.rating) AS avgRating,
    count(r) AS ratingCount
RETURN
    g.name AS genre,
    round(avgRating, 3) AS avgRating,
    ratingCount
ORDER BY avgRating DESC, ratingCount DESC;


// ------------------------------------------------------------
// Query 5
// "Users with similar tastes also watched" recommendation
// Target user: userId=1
// ------------------------------------------------------------

MATCH (target:User {userId: 1})-[r1:RATED]->(liked:Movie)
WHERE r1.rating >= 4

MATCH (similar:User)-[r2:RATED]->(liked)
WHERE similar <> target
  AND r2.rating >= 4

WITH
    target,
    similar,
    count(DISTINCT liked) AS commonLikedMovies
ORDER BY commonLikedMovies DESC
LIMIT 50

MATCH (similar)-[rec:RATED]->(candidate:Movie)
WHERE rec.rating >= 4
  AND NOT EXISTS {
      MATCH (target)-[:RATED]->(candidate)
  }

WITH
    candidate,
    count(DISTINCT similar) AS supportingUsers,
    avg(rec.rating) AS avgSimilarUserRating,
    sum(commonLikedMovies) AS similaritySupport

RETURN
    candidate.movieId AS movieId,
    candidate.title AS title,
    candidate.year AS year,
    supportingUsers,
    round(avgSimilarUserRating, 3) AS avgSimilarUserRating,
    similaritySupport
ORDER BY
    supportingUsers DESC,
    similaritySupport DESC,
    avgSimilarUserRating DESC,
    title;


    // ------------------------------------------------------------
// Query 6
// Shortest connection between two users through rated movies
// ------------------------------------------------------------

MATCH (u1:User {userId: 1}),
      (u2:User {userId: 6040})
MATCH p = shortestPath((u1)-[:RATED*..6]-(u2))
RETURN
    u1.userId AS user1,
    u2.userId AS user2,
    length(p) AS pathLength,
    [n IN nodes(p) |
        CASE
            WHEN n:User THEN 'User ' + toString(n.userId)
            WHEN n:Movie THEN n.title
            ELSE 'Unknown'
        END
    ] AS path;