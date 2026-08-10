// ============================================================
// Part 5 — Graph algorithms through Neo4j GDS
// ============================================================


// ============================================================
// 5.1. PageRank on a movie co-rating graph
// ============================================================


// ------------------------------------------------------------
// Step 1. Materialize Movie–Movie co-rating relationships.
//
// Two movies are connected when the same users rated both
// movies highly (rating >= 4).
// weight = number of common users.
// ------------------------------------------------------------

MATCH (m1:Movie)<-[r1:RATED]-(u:User)-[r2:RATED]->(m2:Movie)
WHERE r1.rating >= 4
  AND r2.rating >= 4
  AND m1.movieId < m2.movieId

WITH
    m1,
    m2,
    count(u) AS weight

WHERE COUNT { (:User)-[:RATED]->(m1) } > 20
  AND COUNT { (:User)-[:RATED]->(m2) } > 20

WITH
    m1,
    m2,
    weight
ORDER BY weight DESC
LIMIT 50000

MERGE (m1)-[co:CO_RATED]->(m2)
SET co.weight = weight;


// ------------------------------------------------------------
// Step 2. Check temporary CO_RATED relationships
// ------------------------------------------------------------

MATCH ()-[r:CO_RATED]->()
RETURN
    count(r) AS coRatedRelationships,
    min(r.weight) AS minWeight,
    round(avg(r.weight), 2) AS avgWeight,
    max(r.weight) AS maxWeight;


// ------------------------------------------------------------
// Step 3. Remove an old GDS projection if it exists.
// This does NOT delete Movie or CO_RATED from Neo4j.
// ------------------------------------------------------------

CALL gds.graph.drop('movieGraph', false)
YIELD graphName;


// ------------------------------------------------------------
// Step 4. Project the Movie graph into GDS memory.
//
// CO_RATED is projected as UNDIRECTED because co-rating
// expresses symmetric similarity between movies.
// ------------------------------------------------------------

CALL gds.graph.project(
    'movieGraph',
    'Movie',
    {
        CO_RATED: {
            orientation: 'UNDIRECTED',
            properties: 'weight'
        }
    }
)
YIELD
    graphName,
    nodeCount,
    relationshipCount
RETURN
    graphName,
    nodeCount,
    relationshipCount;


// ------------------------------------------------------------
// Step 5. Weighted PageRank
// ------------------------------------------------------------

CALL gds.pageRank.stream(
    'movieGraph',
    {
        relationshipWeightProperty: 'weight',
        maxIterations: 20,
        dampingFactor: 0.85
    }
)
YIELD nodeId, score

WITH
    gds.util.asNode(nodeId) AS m,
    score

RETURN
    m.movieId AS movieId,
    m.title AS title,
    m.year AS year,
    round(score, 6) AS pageRank,
    COUNT { (:User)-[:RATED]->(m) } AS ratingCount,
    COUNT { (m)-[:CO_RATED]-() } AS coRatedDegree
ORDER BY pageRank DESC
LIMIT 10;


// ------------------------------------------------------------
// Step 6. Cleanup after PageRank.
// The result table has already been returned, so the temporary
// GDS projection and CO_RATED relationships are no longer needed.
// ------------------------------------------------------------

CALL gds.graph.drop('movieGraph', false)
YIELD graphName
RETURN graphName;

MATCH ()-[r:CO_RATED]->()
DELETE r;


// ============================================================
// 5.2. Louvain community detection on users
// ============================================================


// ------------------------------------------------------------
// Step 1. Materialize User–User similarity relationships.
//
// Initial experiment with rating >= 4 exceeded the available
// Neo4j transaction-memory limit on the full MovieLens 1M graph.
// Therefore exact 5-star ratings are used here.
//
// Two users are similar when both rated the same movies with 5.
// weight = number of movies rated 5 by both users.
// ------------------------------------------------------------

MATCH (u1:User)-[r1:RATED]->(m:Movie)<-[r2:RATED]-(u2:User)
WHERE r1.rating = 5
  AND r2.rating = 5
  AND u1.userId < u2.userId

WITH
    u1,
    u2,
    count(m) AS weight

WITH
    u1,
    u2,
    weight
ORDER BY weight DESC
LIMIT 50000

MERGE (u1)-[sim:SIMILAR]->(u2)
SET sim.weight = weight;


// ------------------------------------------------------------
// Step 2. Check SIMILAR relationships
// ------------------------------------------------------------

MATCH ()-[r:SIMILAR]->()
RETURN
    count(r) AS similarRelationships,
    min(r.weight) AS minWeight,
    round(avg(r.weight), 2) AS avgWeight,
    max(r.weight) AS maxWeight;


// ------------------------------------------------------------
// Step 3. Remove an old User GDS projection if it exists
// ------------------------------------------------------------

CALL gds.graph.drop('userSimilarity', false)
YIELD graphName;


// ------------------------------------------------------------
// Step 4. Project User similarity graph
// ------------------------------------------------------------

CALL gds.graph.project(
    'userSimilarity',
    'User',
    {
        SIMILAR: {
            orientation: 'UNDIRECTED',
            properties: 'weight'
        }
    }
)
YIELD
    graphName,
    nodeCount,
    relationshipCount
RETURN
    graphName,
    nodeCount,
    relationshipCount;


// ------------------------------------------------------------
// Step 5. Run weighted Louvain and write community IDs
// ------------------------------------------------------------

CALL gds.louvain.write(
    'userSimilarity',
    {
        relationshipWeightProperty: 'weight',
        writeProperty: 'louvainCommunity'
    }
)
YIELD
    communityCount,
    modularity,
    modularities,
    ranLevels,
    nodePropertiesWritten
RETURN
    communityCount,
    modularity,
    modularities,
    ranLevels,
    nodePropertiesWritten;


// ------------------------------------------------------------
// Step 6. Ten largest communities
// ------------------------------------------------------------

MATCH (u:User)
WHERE u.louvainCommunity IS NOT NULL
RETURN
    u.louvainCommunity AS communityId,
    count(*) AS communitySize
ORDER BY communitySize DESC
LIMIT 10;


// ------------------------------------------------------------
// Step 7. Top three genres for EVERY detected community.
//
// Every Louvain community is preserved, including singleton
// communities whose user has no ratings >= 4. In that edge case
// topGenres is returned as an empty list rather than dropping the
// whole community from the result.
// ------------------------------------------------------------

MATCH (u:User)
WHERE u.louvainCommunity IS NOT NULL

WITH
    u.louvainCommunity AS communityId,
    collect(u) AS members,
    count(*) AS communitySize

UNWIND members AS member

OPTIONAL MATCH (member)-[r:RATED]->(m:Movie)-[:HAS_GENRE]->(g:Genre)
WHERE r.rating >= 4

WITH
    communityId,
    communitySize,
    g.name AS genre,
    count(r) AS highRatings

ORDER BY
    communityId,
    highRatings DESC,
    genre

WITH
    communityId,
    communitySize,
    [
        x IN collect(
            CASE
                WHEN genre IS NULL THEN null
                ELSE {
                    genre: genre,
                    highRatings: highRatings
                }
            END
        )
        WHERE x IS NOT NULL
    ][0..3] AS topGenres

RETURN
    communityId,
    communitySize,
    topGenres
ORDER BY
    communitySize DESC,
    communityId;


// ------------------------------------------------------------
// Step 8. Compact analytical view: top genres only for
// non-singleton communities.
//
// This second query is used for a readable screenshot and for the
// discussion in README. It does NOT replace Step 7; it only filters
// the full result to the communities that contain more than one user.
// ------------------------------------------------------------

MATCH (u:User)
WHERE u.louvainCommunity IS NOT NULL

WITH
    u.louvainCommunity AS communityId,
    collect(u) AS members,
    count(*) AS communitySize

WHERE communitySize > 1

UNWIND members AS member

MATCH (member)-[r:RATED]->(m:Movie)-[:HAS_GENRE]->(g:Genre)
WHERE r.rating >= 4

WITH
    communityId,
    communitySize,
    g.name AS genre,
    count(*) AS highRatings

ORDER BY
    communityId,
    highRatings DESC,
    genre

WITH
    communityId,
    communitySize,
    collect({
        genre: genre,
        highRatings: highRatings
    })[0..3] AS topGenres

RETURN
    communityId,
    communitySize,
    topGenres
ORDER BY communitySize DESC;

// ============================================================
// 5.3. Dijkstra shortest path between users
// ============================================================

// For the "small-world" analysis the graph is treated as
// unweighted: one SIMILAR relationship = one hop.
//
// SIMILAR.weight represents similarity strength, not distance,
// therefore it is intentionally NOT used as Dijkstra cost.

MATCH (source:User)
WHERE source.louvainCommunity = 4168

WITH source
ORDER BY source.userId
LIMIT 1

MATCH (target:User)
WHERE target.louvainCommunity = 4168
  AND target <> source

WITH source, target
ORDER BY target.userId DESC
LIMIT 1

CALL gds.shortestPath.dijkstra.stream(
    'userSimilarity',
    {
        sourceNode: source,
        targetNode: target
    }
)
YIELD
    sourceNode,
    targetNode,
    totalCost,
    nodeIds,
    costs

RETURN
    gds.util.asNode(sourceNode).userId AS sourceUser,
    gds.util.asNode(targetNode).userId AS targetUser,
    toInteger(totalCost) AS pathLength,
    size(nodeIds) - 2 AS intermediateUsers,
    [nodeId IN nodeIds |
        gds.util.asNode(nodeId).userId
    ] AS pathUsers,
    costs;


    // ------------------------------------------------------------
// Additional Dijkstra experiment:
// three deterministic pairs from each non-singleton community
// ------------------------------------------------------------

MATCH (u:User)
WHERE u.louvainCommunity IN [4168, 5681, 4343]

WITH
    u.louvainCommunity AS communityId,
    u
ORDER BY
    communityId,
    u.userId

WITH
    communityId,
    collect(u) AS members

UNWIND [
    {
        source: members[0],
        target: members[size(members) - 1]
    },
    {
        source: members[1],
        target: members[size(members) - 2]
    },
    {
        source: members[2],
        target: members[size(members) - 3]
    }
] AS pair

CALL gds.shortestPath.dijkstra.stream(
    'userSimilarity',
    {
        sourceNode: pair.source,
        targetNode: pair.target
    }
)
YIELD
    totalCost,
    nodeIds

RETURN
    communityId,
    pair.source.userId AS sourceUser,
    pair.target.userId AS targetUser,
    toInteger(totalCost) AS pathLength,
    size(nodeIds) - 2 AS intermediateUsers,
    [nodeId IN nodeIds |
        gds.util.asNode(nodeId).userId
    ] AS pathUsers

ORDER BY
    communityId,
    sourceUser;


// ============================================================
// 5.4. Neo4j Browser visualizations for README
// ============================================================

// ------------------------------------------------------------
// Visualization 1. Exact path returned by the Dijkstra example.
// This query is only for Neo4j Browser graph rendering; the GDS
// Dijkstra calculation itself is performed above.
// ------------------------------------------------------------

MATCH (u1:User {userId: 17})-[r1:SIMILAR]-(u2:User {userId: 1741})
MATCH (u2)-[r2:SIMILAR]-(u3:User {userId: 6040})
RETURN u1, r1, u2, r2, u3;


// ------------------------------------------------------------
// Visualization 2. Local similarity neighborhood of User 17.
// ------------------------------------------------------------

MATCH (u:User {userId: 17})-[r:SIMILAR]-(other:User)
RETURN u, r, other
ORDER BY r.weight DESC
LIMIT 10;


// ------------------------------------------------------------
// Visualization 3. Fragment of the largest Louvain community.
// Limiting the number of relationships keeps the Browser graph
// readable while preserving a real fragment of the community.
// ------------------------------------------------------------

MATCH (u:User)-[r:SIMILAR]-(v:User)
WHERE u.louvainCommunity = 4168
  AND v.louvainCommunity = 4168
  AND u.userId < v.userId
RETURN u, r, v
ORDER BY r.weight DESC
LIMIT 15;


// ============================================================
// Final cleanup after Louvain, Dijkstra, and visualizations
// ============================================================

CALL gds.graph.drop('userSimilarity', false)
YIELD graphName
RETURN graphName;

MATCH ()-[r:SIMILAR]->()
DELETE r;

// Verification: the temporary similarity relationships are gone.
MATCH ()-[r:SIMILAR]->()
RETURN count(r) AS similarRemaining;

