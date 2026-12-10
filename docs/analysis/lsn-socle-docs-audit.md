# Audit of the lsn-socle documentation (2026-12-10)

Read-only review of the documentation of [`lsn-socle`](https://github.com/startxfr/lsn-socle) at commit `5dffbd5` (README, CLAUDE.md,
CHANGELOG, ADR-0001 to ADR-0005, WP-0001, WP-0002, the Makefile and CI as far as they document behaviour), by lsn-documentaliste.
Nothing in lsn-socle was changed. Method: every page read in full; every link to lsn-startx-context and lsn-operator checked against their
`origin/main`; the claims compared with lsn-startx-context [ADR-0024](../adr/ADR-0024-lsn-socle.md), [WP-0010](../wp/WP-0010-release-roadmap.md)
and [WP-0012](../wp/WP-0012-openshift-baseline-compact-okd.md), and with the layout of the lsn-operator documentation.

## What is good

- The scope is clear in the first screen of the README: what it does, where it stops (the prerequisites of `lsn-operator`), and a plain
  statement that nothing is implemented yet.
- The five ADRs are short, in MADR form, with the options considered and the consequences. The "who runs what" rule of ADR-0004 is unusually
  clear and is repeated in CLAUDE.md where the sessions need it.
- The WPs have an objective, a scope with an explicit "Out", dated tasks with an owner and a size, and measurable done criteria.
- Every link to the two other repositories resolves on `origin/main`. The source files that ADR-0005 names (`scripts/preflight.sh`,
  `tests/uwm-scrape.yaml`) exist.
- Commit and branch rules match the workspace rules of lsn-startx-context.

## Fix now (inconsistencies and stale facts)

| # | Where | Problem | Proposed fix |
|---|---|---|---|
| 1 | README "Targets" against ADR-0024 | The two lists differ. ADR-0024 puts Hetzner among managed Kubernetes and limits OpenShift on bare metal instances to AWS, Azure, GCP and Scaleway. The README gives Hetzner no managed Kubernetes ("only if a managed offer exists (to check)") and adds OpenShift on OVHcloud and Hetzner bare metal. | Decide which list holds, and align the other: a lsn-socle ADR if the README is right (it keeps its own scope decisions, ADR-0024 only records that the project exists), or a fix of ADR-0024 through lsn-main. |
| 2 | WP-0001, "Out" | "the Barman Cloud plugin (needed by lsn-operator `v0.8` backups)": the backups moved to `v0.10` when the roadmap was replanned (context ADR-0023, operator WP-0007). | Write `v0.10`, and point to operator WP-0007. |
| 3 | README, "Status: design" | The status is true for the code, but WP-0001 T1 is done: the collection metadata, the offline checks and the CI exist. A reader cannot tell. | Keep "design", add one sentence: "the skeleton, `make check` and CI exist, no role yet". Update it at each WP task. |
| 4 | README "How" | The collection layout (roles, one playbook per target, `extensions/tofu/`) is written in the present tense, but none of it exists. | Label it "planned layout" and link ADR-0002, or move the list into a short "Layout" section that carries a status column. |
| 5 | CHANGELOG | "From the first release it is generated from the Conventional Commits", but no generator is configured (lsn-operator has a `cliff.toml`). | Say "by hand until a generator is configured", or add the configuration in WP-0001 T1 or T8. |

## Add (gaps), by priority

1. **`docs/architecture.md`** (small). One diagram and one page: the person, the environment file, Ansible, OpenTofu and `openshift-install`,
   the state bucket, the cluster, the `prerequisites` role, the `check` role, and the hand-over to `lsn-operator`; and what is written where
   (the outputs outside every repository, ADR-0004). lsn-operator has the equivalent. It is the page that every ADR currently assumes.
2. **A target support table with a status per target** (in the README or `docs/targets.md`): `planned`, `in progress`, `tested on <date>`,
   `supported`, with the version of OpenShift, OKD or Kubernetes that was run. Fourteen target combinations are listed today with no
   status, which promises more than a design can. WP-0001 and WP-0002 would update it.
3. **`docs/compatibility.md`**: which `lsn-socle` version builds which cluster versions (OpenShift 4.22.z, OKD, EKS, ...) and passes the
   `check` role for which `lsn-operator` versions. lsn-operator has one for its own matrix; the `check` role of WP-0001 T6 reads it, so the two
   must stay in step. Needed before `v0.12` (2027-03-05).
4. **`SECURITY.md` and `CONTRIBUTING.md`.** The repository handles pull secrets, cloud credentials paths, kubeconfigs and `kubeadmin`
   passwords: it needs a "how to report a flaw" page. The README "Contributing" section is four lines; a CONTRIBUTING page would carry the
   checklist (`make check`, ADR or WP for a decision, Conventional Commits, signed, no secret, who runs what, how to read a plan before an apply).
5. **User guide, written with the code** (`docs/user-guide/`, WP-0001 T8 is the place): getting started on `aws-ipi`, the **environment file
   reference** (every key, type, default, example; it is the contract of the project), the inputs and where they go (a table of the files in
   `~/.config/lsn/secrets/`, their modes), the bootstrap of the state bucket, the first run step by step with what each command creates, the teardown, and
   troubleshooting. The reference should be drafted **before** T4: an environment file written first, then the roles, avoids reworking both.
6. **A teardown and cost page.** The WP-0001 done criteria says "the teardown leaves no resource of the run in the account (checked by the user)".
   Make that checkable: tag every cloud resource of a run (`lsn-socle=<cluster>`), and document the read-only listing command that the user runs to
   check, with an estimate of what a run costs (the WP says "a few dollars of EC2").
7. **A glossary** (half a page): SNO, compact, IPI, UPI, ABI, ROSA, ARO, OKD, SCC, ODF, OBC, socle. The README uses them all in its first table.
8. **Quick start and contributor prerequisites in the README.** The planned command of ADR-0002 (`ansible-playbook startx.lasuite_socle.<target> -e @<env>.yml --tags plan|apply|prerequisites|check`) as a "planned usage" block; and what a contributor installs
   (ansible-core 2.18+, OpenTofu 1.10+, podman or docker for `ansible-test sanity`, `requirements-dev.txt`).

## Work packages and decisions

- **Open questions of WP-0001 are in "Notes"**: the AWS account and region, the Route 53 zone or delegated sub-zone, the OpenShift version pin, the
  name of the throwaway cluster. Turn them into a "Decisions needed" table (question, owner, answer, date), so that a task that waits for one is visible and the answer is recorded.
- **No WP for the roadmap items after the first two** (ROSA, EKS, the other clouds, the on-premises installers). A draft WP each, or one
  "roadmap" WP, lets the target dates exist and lets the progress report count them. Keep them short (objective, out, three tasks, status `draft`).
- **ADRs to write when the question comes, not before:** the OpenShift version pin and upgrade policy; the test strategy (Molecule or a
  real cluster, who pays); the naming and tagging of cloud resources (see item 6); the versioning of the environment file.
- **The tracking is not in the progress report.** `lsn-progress` reads the WPs of lsn-startx-context only, and WP-0010 cites lsn-operator WPs as
  "operator WP-NNNN". `lsn-socle` WP-0002 is a dependency of the `v0.12` gate, but the `v0.12` row of WP-0010 still cites the context WP-0012 (handed over). Proposal for
  lsn-main and lsn-assist: cite "socle WP-NNNN" in column 4 or 5, and teach the parser the prefix.

## On the lsn-startx-context side (for lsn-main)

- `environments/openshift/README.md` and the guides do not point to `lsn-socle`. ADR-0005 of lsn-socle promises that "each README says which copy is current" while the baseline
  exists in both places: add a pointer line now ("the hand-built baseline, being moved to lsn-socle, ADR-0005").
- The demo guide and the Messages guide start from "a cluster that already has its prerequisites". When `aws-ipi` works, add a line pointing to `lsn-socle` for building that cluster.
- WP-0010 `v0.12` row: cite `socle WP-0002` instead of the handed-over WP-0012 (see above).

## Housekeeping

- The ignored folders `build/` and `.ansible/` of a working copy hold full copies of the documentation (`make sanity` builds one). A link or text search from the repository root counts
  every page three times: exclude them in tools, and `make clean` removes `build/` (it does not remove `.ansible/`; add it).

## Offer

lsn-documentaliste can draft, one commit each and for lsn-main's review, the items 1, 3, 4 and 7 of "Add" (architecture, compatibility skeleton, SECURITY and CONTRIBUTING, glossary), the
README fixes 1 to 5, the "Decisions needed" table of WP-0001, and the environment file reference as soon as lsn-socle sketches the keys.
