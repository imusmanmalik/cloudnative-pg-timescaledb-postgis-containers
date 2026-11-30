\set ON_ERROR_STOP on

-- Optional exact-version expectations. Passed by the caller via psql -v (empty = skip),
-- so the same script works across every matrix cell while CI can assert the pinned build.
-- These are the real version gate for the ABI-mismatch class from issues #54/#56: they
-- confirm the installed extension version equals the apt pin, not just that it loaded.
\if :{?expected_timescaledb}
\else
  \set expected_timescaledb ''
\endif
\if :{?expected_toolkit}
\else
  \set expected_toolkit ''
\endif
\if :{?expected_postgis}
\else
  \set expected_postgis ''
\endif
\if :{?expected_pgrouting}
\else
  \set expected_pgrouting ''
\endif

CREATE EXTENSION postgis;
CREATE EXTENSION postgis_topology;
CREATE EXTENSION timescaledb;
CREATE EXTENSION timescaledb_toolkit;
CREATE EXTENSION pgrouting;
CREATE EXTENSION address_standardizer;
CREATE EXTENSION address_standardizer_data_us;

-- PGDG packages the tiger geocoder for PostgreSQL 16 and later only.
SELECT current_setting('server_version_num')::int >= 160000 AS has_tiger_geocoder \gset
\if :has_tiger_geocoder
CREATE EXTENSION postgis_tiger_geocoder CASCADE;
\endif

-- psql does not interpolate :'var' inside dollar-quoted blocks, so the expectation is
-- compared in plain SQL: on mismatch a descriptive string is cast to int, which fails
-- the cast (message included) and, under ON_ERROR_STOP, aborts the run.
SELECT CASE
  WHEN :'expected_timescaledb' <> '' AND extversion <> :'expected_timescaledb'
  THEN ('timescaledb version ' || extversion || ', expected ' || :'expected_timescaledb')::int
  ELSE 0 END AS timescaledb_version_ok
FROM pg_extension WHERE extname = 'timescaledb';

SELECT CASE
  WHEN :'expected_toolkit' <> '' AND extversion <> :'expected_toolkit'
  THEN ('toolkit version ' || extversion || ', expected ' || :'expected_toolkit')::int
  ELSE 0 END AS toolkit_version_ok
FROM pg_extension WHERE extname = 'timescaledb_toolkit';

SELECT CASE
  WHEN :'expected_postgis' <> '' AND position(:'expected_postgis' in postgis_lib_version()) = 0
  THEN ('postgis lib ' || postgis_lib_version() || ', expected ' || :'expected_postgis')::int
  ELSE 0 END AS postgis_version_ok;

SELECT CASE
  WHEN :'expected_pgrouting' <> '' AND extversion <> :'expected_pgrouting'
  THEN ('pgrouting version ' || extversion || ', expected ' || :'expected_pgrouting')::int
  ELSE 0 END AS pgrouting_version_ok
FROM pg_extension WHERE extname = 'pgrouting';

-- TimescaleDB functional: hypertable + insert
CREATE TABLE metrics(ts timestamptz NOT NULL, value double precision);
SELECT create_hypertable('metrics', by_range('ts'));
INSERT INTO metrics SELECT now() - (g || ' min')::interval, g FROM generate_series(1, 10) g;
SELECT count(*) AS hypertable_rows FROM metrics;

-- Toolkit functional: build a percentile sketch and query it
SELECT approx_percentile(0.5, percentile_agg(value))::numeric(10, 2) AS toolkit_median FROM metrics;

-- PostGIS functional: geometry construction + distance
SELECT ST_AsText(ST_MakePoint(1, 2)) AS point;
SELECT round(ST_Distance(ST_MakePoint(0, 0), ST_MakePoint(3, 4))::numeric, 1) AS distance;

-- pgRouting functional: shortest path on a trivial graph
CREATE TABLE public.route_edges(id bigint, source bigint, target bigint, cost double precision, reverse_cost double precision);
INSERT INTO public.route_edges VALUES (1, 1, 2, 1, 1), (2, 2, 3, 1, 1), (3, 1, 3, 5, 5);
SELECT count(*) AS route_hops
FROM pgr_dijkstra('SELECT id, source, target, cost, reverse_cost FROM public.route_edges', 1, 3);

-- address_standardizer functional: parse a US address with the bundled rules
SELECT (standardize_address('us_lex', 'us_gaz', 'us_rules',
  '1 Main St, Boston, MA 02101')).name AS standardized_street;

-- TimescaleDB scheduled jobs: a PostgreSQL minor release can break the job runner while
-- every foreground query still works, so wait for the scheduler to run each job once.
CREATE PROCEDURE public.smoke_job(job_id int, config jsonb) LANGUAGE plpgsql AS $$ BEGIN PERFORM 1; END $$;
SELECT add_job('public.smoke_job', '1s') AS smoke_job_id;
ALTER TABLE metrics SET (timescaledb.compress);
SELECT add_compression_policy('metrics', interval '1 hour') AS compression_job_id;

DO $$
DECLARE
  not_run int;
  failures text;
BEGIN
  FOR attempt IN 1..120 LOOP
    SELECT count(*) INTO not_run
    FROM timescaledb_information.jobs j
    LEFT JOIN timescaledb_information.job_stats s USING (job_id)
    WHERE j.job_id >= 1000 AND coalesce(s.total_runs, 0) = 0;
    EXIT WHEN not_run = 0;
    PERFORM pg_sleep(0.5);
  END LOOP;
  IF not_run > 0 THEN
    RAISE EXCEPTION '% scheduled jobs did not run within 60s', not_run;
  END IF;

  SELECT string_agg(format('job %s: %s', s.job_id, coalesce(e.err_message, 'no error recorded')), '; ')
  INTO failures
  FROM timescaledb_information.job_stats s
  LEFT JOIN LATERAL (
    SELECT err_message FROM timescaledb_information.job_errors e
    WHERE e.job_id = s.job_id ORDER BY e.start_time DESC LIMIT 1
  ) e ON true
  WHERE s.job_id >= 1000 AND s.total_failures > 0;
  IF failures IS NOT NULL THEN
    RAISE EXCEPTION 'scheduled jobs failed: %', failures;
  END IF;
END $$;

-- Report installed extension versions
SELECT extname, extversion FROM pg_extension ORDER BY extname;
