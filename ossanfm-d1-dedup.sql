-- ossanfm D1 duplicate cleanup (prepared 2026-12-19, tested on the Parquet snapshot)
-- Removes duplicate Episodes rows created when the feed spelled links
-- relatively ("/episode/320") plus one row whose link points at the wrong
-- episode (412 title with /episode/421 link). Shownotes are merged into the
-- surviving row first (union by title+link), so no link is lost.
--
-- Before running: take a backup
--   bunx wrangler d1 export ossanfm_episodes --remote --output backup.sql
-- Run:
--   bunx wrangler d1 execute ossanfm_episodes --remote --file ossanfm-d1-dedup.sql
-- Then regenerate Parquet (check-ossanfm-feed workflow_dispatch with force=true).

-- 1) Merge Shownotes from relative-link duplicates into the canonical row.
INSERT INTO Shownotes (episodeId, title, link, createdAt)
SELECT c.id, s.title, s.link, s.createdAt
FROM Episodes d
JOIN Episodes c
  ON c.title = d.title
 AND c.pubDate = d.pubDate
 AND c.link = 'https://ossan.fm' || d.link
JOIN Shownotes s ON s.episodeId = d.id
WHERE d.link LIKE '/%'
  AND NOT EXISTS (
    SELECT 1 FROM Shownotes x
    WHERE x.episodeId = c.id AND x.title = s.title AND x.link = s.link
  );

-- 2) Delete the relative-link duplicates and their Shownotes.
DELETE FROM Shownotes
WHERE episodeId IN (SELECT id FROM Episodes WHERE link LIKE '/%');
DELETE FROM Episodes WHERE link LIKE '/%';

-- 3) Remaining title+pubDate duplicates: keep the row whose link matches the
--    episode number in the title, merge Shownotes into it, delete the rest.
INSERT INTO Shownotes (episodeId, title, link, createdAt)
SELECT c.id, s.title, s.link, s.createdAt
FROM Episodes d
JOIN Episodes c
  ON c.title = d.title
 AND c.pubDate = d.pubDate
 AND c.id <> d.id
 AND c.link = 'https://ossan.fm/episode/' || substr(c.title, 1, instr(c.title, '.') - 1)
JOIN Shownotes s ON s.episodeId = d.id
WHERE d.link <> 'https://ossan.fm/episode/' || substr(d.title, 1, instr(d.title, '.') - 1)
  AND NOT EXISTS (
    SELECT 1 FROM Shownotes x
    WHERE x.episodeId = c.id AND x.title = s.title AND x.link = s.link
  );

DELETE FROM Shownotes
WHERE episodeId IN (
  SELECT d.id FROM Episodes d
  WHERE EXISTS (
    SELECT 1 FROM Episodes c
    WHERE c.title = d.title AND c.pubDate = d.pubDate AND c.id <> d.id
      AND c.link = 'https://ossan.fm/episode/' || substr(c.title, 1, instr(c.title, '.') - 1)
  )
  AND d.link <> 'https://ossan.fm/episode/' || substr(d.title, 1, instr(d.title, '.') - 1)
);
DELETE FROM Episodes
WHERE id IN (
  SELECT d.id FROM Episodes d
  WHERE EXISTS (
    SELECT 1 FROM Episodes c
    WHERE c.title = d.title AND c.pubDate = d.pubDate AND c.id <> d.id
      AND c.link = 'https://ossan.fm/episode/' || substr(c.title, 1, instr(c.title, '.') - 1)
  )
  AND d.link <> 'https://ossan.fm/episode/' || substr(d.title, 1, instr(d.title, '.') - 1)
);

-- Verification (expect: 430 episodes, 0 relative links, 0 duplicate groups)
SELECT COUNT(*) AS episodes FROM Episodes;
SELECT COUNT(*) AS relative_links FROM Episodes WHERE link LIKE '/%';
SELECT COUNT(*) AS duplicate_groups FROM (
  SELECT title, pubDate FROM Episodes GROUP BY title, pubDate HAVING COUNT(*) > 1
);
SELECT COUNT(*) AS shownotes FROM Shownotes;
