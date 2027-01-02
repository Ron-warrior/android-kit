# Releases

- Unreleased (Round 15, 2027-01-02) — Added `tools/kit-upgrade.sh` (one-command pin upgrade with `--check`), selftest coverage, identical `docs/KITS-INDEX.md`, and the README "One-command upgrade" section; newest tag stays `v0.3.0`. CI run `53263192246` green. Proof on temporary branch `r15-upgrade-proof` in PocoCast: upgrade from `v0.2.0` to `v0.3.0` rewritten files passed Kit check run `53264067757` green; branch deleted, app main unchanged.
- v0.3.0 — Annotated tag cut at `20c00c867ec26fcbdc9c8e47d6706c08bb8f9668` (tag object `a1da65643fc285b3f6440510bd1423adab571f4f`); includes the kit-check version guard (fails old or unknown pins), docs/UPGRADE.md and TEMPLATE.md; adopters moved to v0.3.0. CI run `53251206797` green.
- v0.2.0 — Tag pin support in kit-check, release sync guard, per-run auto-versioned publishing with provenance, and adoption docs.
- v0.1.0 — Initial shared Android build, signing, verification and release workflow kit.
