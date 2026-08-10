// ============================================================
// Part 4 — Supernode detection
// ============================================================


// ------------------------------------------------------------
// Query 1
// Nodes with the highest degree in the whole graph
// ------------------------------------------------------------

MATCH (n)
WITH
    n,
    labels(n)[0] AS label,
    COUNT { (n)--() } AS degree
RETURN
    label,
    CASE
        WHEN n:User THEN 'User ' + toString(n.userId)
        WHEN n:Movie THEN n.title
        WHEN n:Genre THEN n.name
        ELSE toString(elementId(n))
    END AS node,
    degree
ORDER BY degree DESC
LIMIT 20;


// ------------------------------------------------------------
// Query 2
// Degree statistics for each node label
// ------------------------------------------------------------

MATCH (n)
WITH
    labels(n)[0] AS label,
    COUNT { (n)--() } AS degree
RETURN
    label,
    count(*) AS nodeCount,
    round(avg(degree), 2) AS avgDegree,
    percentileCont(degree, 0.95) AS p95Degree,
    max(degree) AS maxDegree
ORDER BY maxDegree DESC;


// ------------------------------------------------------------
// Query 3
// Genre nodes ordered by degree
// ------------------------------------------------------------

MATCH (g:Genre)<-[:HAS_GENRE]-(m:Movie)
RETURN
    g.name AS genre,
    count(m) AS degree
ORDER BY degree DESC;


// ------------------------------------------------------------
// Query 4
// Users with the highest number of ratings
// ------------------------------------------------------------

MATCH (u:User)-[r:RATED]->(:Movie)
RETURN
    u.userId AS userId,
    count(r) AS degree
ORDER BY degree DESC
LIMIT 10;


// ------------------------------------------------------------
// Query 5
// Movies with the highest total degree
// RATED edges + HAS_GENRE edges
// ------------------------------------------------------------

MATCH (m:Movie)
RETURN
    m.movieId AS movieId,
    m.title AS title,
    COUNT { (m)--() } AS degree,
    COUNT { (:User)-[:RATED]->(m) } AS ratingDegree,
    COUNT { (m)-[:HAS_GENRE]->(:Genre) } AS genreDegree
ORDER BY degree DESC
LIMIT 10;