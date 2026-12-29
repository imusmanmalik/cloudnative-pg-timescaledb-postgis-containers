# TimescaleDB + PostGIS containers for CloudNativePG

[![Bake Images](https://github.com/imusmanmalik/cloudnative-pg-timescaledb-postgis-containers/actions/workflows/bake.yml/badge.svg)](https://github.com/imusmanmalik/cloudnative-pg-timescaledb-postgis-containers/actions/workflows/bake.yml)
[![Validate](https://github.com/imusmanmalik/cloudnative-pg-timescaledb-postgis-containers/actions/workflows/validate.yml/badge.svg)](https://github.com/imusmanmalik/cloudnative-pg-timescaledb-postgis-containers/actions/workflows/validate.yml)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[![GHCR](https://img.shields.io/badge/ghcr.io-timescaledb--postgis-2496ED?logo=docker&logoColor=white)](https://github.com/imusmanmalik/cloudnative-pg-timescaledb-postgis-containers/pkgs/container/timescaledb-postgis)

Operand images for [CloudNativePG](https://cloudnative-pg.io) with **TimescaleDB**, **TimescaleDB Toolkit**, **PostGIS** and **pgRouting** added to the official CloudNativePG PostgreSQL images.

The images use the same [Docker Bake](https://docs.docker.com/build/bake/) setup that CloudNativePG uses for its own operands. Each image is the upstream `ghcr.io/cloudnative-pg/postgresql` base plus one extension layer. Every published image gets an SBOM, provenance and a cosign signature.

## Highlights

- Based on the official operand image. It runs as `USER 26` with the upstream entrypoint, so it drops straight into a `Cluster`.
- Every extension version is pinned per PostgreSQL major or distribution. A rebuild does not change extension versions.
- PostgreSQL 15 to 18 on Debian **bookworm** and **trixie**, in **standard** and **system** flavours.
- Every standard image is built for amd64 and arm64 and smoke-tested at its pinned extension versions, both on each PR that changes the build and before every build that publishes.
- Renovate tracks the apt pins. A weekly bake rebuilds on the latest CloudNativePG base, so PostgreSQL minor and security updates come through.

## What is inside

| Extension | Source | Version pinned |
|-----------|--------|----------------|
| `timescaledb` + loader | packagecloud (`timescale/timescaledb`) | per PostgreSQL major and distro |
| `timescaledb_toolkit` | packagecloud | per PostgreSQL major and distro |
| `postgis`, `postgis_topology` | PGDG | per distro |
| `address_standardizer`, `address_standardizer_data_us` | PGDG | per distro |
| `postgis_tiger_geocoder` | PGDG, PostgreSQL 16 and later only | per distro |
| `pgrouting` | PGDG | per distro |

The CloudNativePG base already has `pgaudit`, `pgvector` and `pg_failover_slots`. The **system** flavour also has Barman Cloud for in-cluster backups.

## Image matrix

All images are published as `ghcr.io/imusmanmalik/timescaledb-postgis`.

| PostgreSQL | bookworm | trixie |
|:----------:|:--------:|:------:|
| 15 | built | built |
| 16 | built | built |
| 17 | built | built |
| 18 | built | built |

Each cell is built as `standard` and `system`, for `linux/amd64` and `linux/arm64`.

PostgreSQL 14 reached end of life on 12 November 2026. CloudNativePG stopped publishing it, so the PostgreSQL 14 builds stopped here too and major 14 is no longer in the image catalogs. Images already published stay in the registry. PostgreSQL 14.25 breaks every TimescaleDB 2.19.3 scheduled job, such as compression and retention policies, and no TimescaleDB release fixes that. Pin `14.24-3.7.0-202611091012-standard-bookworm` or `14.24-3.7.0-202611091012-system-bookworm` until you upgrade. Plan an upgrade to a newer major, and see the [14 to 15 upgrade notes](https://github.com/imusmanmalik/cloudnative-pg-timescaledb-postgis-containers/issues/51) for the Toolkit step.

## Tags

```
<pgMajor>-<postgis>-<type>-<distro>              # rolling, e.g. 17-3.7.1-standard-trixie
<pgFull>-<postgis>-<type>-<distro>               # e.g. 17.12-3.7.1-standard-trixie
<pgFull>-<postgis>-<YYYYMMDDhhmm>-<type>-<distro> # immutable, e.g. 17.12-3.7.1-202612281352-standard-trixie
```

The TimescaleDB and Toolkit versions are in the image labels `io.timescaledb.version` and `io.timescaledb.toolkit.version`, not in the tag.

Use the immutable dated tag or a digest in production. Rolling tags move when packages change. A pinned digest also prevents ABI mismatches, where the installed library and the default extension version disagree after a silent package upgrade.

The PostGIS version is part of every tag. When it changes, tags with the old version stop moving and get no more PostgreSQL or Debian updates. Switch to the new tag, or use an image catalog, which always lists the current images.

A new image does not update the extensions inside an existing database. After a rollout that moves an extension to a newer version, update it in each database that has it. Run the TimescaleDB update as the first command of a new session, for example `psql -X`.

```sql
ALTER EXTENSION timescaledb UPDATE;
ALTER EXTENSION timescaledb_toolkit UPDATE;
ALTER EXTENSION postgis UPDATE;
ALTER EXTENSION postgis_topology UPDATE;
ALTER EXTENSION pgrouting UPDATE;
```

## Quickstart

Create a single-instance cluster from an image.

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata:
  name: cluster-example
spec:
  instances: 1
  imageName: ghcr.io/imusmanmalik/timescaledb-postgis:17.12-3.7.1-standard-trixie
  postgresql:
    shared_preload_libraries:
      - timescaledb
  bootstrap:
    initdb:
      postInitTemplateSQL:
        - CREATE EXTENSION timescaledb;
        - CREATE EXTENSION timescaledb_toolkit;
        - CREATE EXTENSION postgis;
        - CREATE EXTENSION postgis_topology;
        - CREATE EXTENSION pgrouting;
  storage:
    size: 1Gi
```

```bash
kubectl apply -f cluster-example.yaml
```

To pick the image by PostgreSQL major instead of a fixed `imageName`, reference a `ClusterImageCatalog` from [`image-catalogs/`](image-catalogs/). The catalogs pin each image by digest.

```yaml
spec:
  imageCatalogRef:
    apiGroup: postgresql.cnpg.io
    kind: ClusterImageCatalog
    name: timescaledb-postgis-standard-trixie
    major: 17
```

Check the installed extensions.

```console
$ kubectl exec -ti cluster-example-1 -- psql app -c '\dx'
        Name         | Version |   Schema   |            Description
---------------------+---------+------------+-----------------------------------
 pgrouting           | 4.1.0   | public     | pgRouting Extension
 plpgsql             | 1.0     | pg_catalog | PL/pgSQL procedural language
 postgis             | 3.7.1   | public     | PostGIS geometry and geography ...
 postgis_topology    | 3.7.1   | topology   | PostGIS topology spatial types ...
 timescaledb         | 2.32.3  | public     | Enables scalable inserts and ...
 timescaledb_toolkit | 1.30.0  | public     | Library of analytical hyperfunc...
```

## Building locally

The local bake file is layered on top of the CloudNativePG source bake file, the same way CI does it.

```bash
# CI checks the CNPG source bake file out at ./source
curl -sSL https://raw.githubusercontent.com/cloudnative-pg/postgres-containers/main/docker-bake.hcl \
  -o source/docker-bake.hcl

# List every resolved target
docker buildx bake -f source/docker-bake.hcl -f docker-bake.hcl --print postgis

# Build one cell for the host arch and load it
docker buildx bake -f source/docker-bake.hcl -f docker-bake.hcl \
  postgis-3-17-standard-trixie \
  --set '*.platform=linux/arm64' --set '*.output=type=docker' \
  --set '*.annotations=' \
  --provenance=false --sbom=false --load
```

`test/smoke.sh` boots an image, creates every extension, runs TimescaleDB, Toolkit, PostGIS and pgRouting queries, and waits until the TimescaleDB scheduler runs a custom job and a compression policy without errors. Set the `EXPECTED_*` variables to also assert exact versions.

```bash
EXPECTED_TIMESCALEDB=2.32.3 EXPECTED_TOOLKIT=1.30.0 EXPECTED_POSTGIS=3.7.1 EXPECTED_PGROUTING=4.1.0 \
  test/smoke.sh ghcr.io/imusmanmalik/timescaledb-postgis:17.12-3.7.1-standard-trixie
```

`validate.yml` runs the same smoke test on every PR that changes the build, and `bake.yml` runs it for each PostgreSQL major before that major is built and published. A failed smoke test stops only its own major, so nothing untested reaches the registry and the other majors still get rebuilt. `e2e.yml` runs the checks weekly against a live CloudNativePG cluster on kind.

## How it stays up to date

- Renovate (`renovate.json`) bumps the TimescaleDB and Toolkit pins from packagecloud, the PostGIS, address_standardizer, tiger geocoder and pgRouting pins from PGDG, and the GitHub Actions. The PGDG pins move together in one PR.
- Each pin bump opens a PR that runs the smoke tests and a full bake of all 16 images.
- The weekly bake smoke-tests every standard image on the current CloudNativePG base images, then rebuilds, publishes, and refreshes the image catalogs. Each PostgreSQL major is tested and published on its own.
- A failed scheduled bake or e2e run is retried once. If it still fails, or the catalog refresh fails, an issue labelled `build-failed` is opened, and the next green scheduled run closes it.
- A daily job deletes `timescaledb-postgis-testing` images older than a week. Production images are never deleted.

## Credits

Built on [CloudNativePG](https://cloudnative-pg.io) and the build setup of its [postgres-containers](https://github.com/cloudnative-pg/postgres-containers) and [postgis-containers](https://github.com/cloudnative-pg/postgis-containers) repositories. TimescaleDB is a product of Timescale, Inc. PostGIS is a project of the OSGeo Foundation.

## License

Available under the [Apache License 2.0](LICENSE).
