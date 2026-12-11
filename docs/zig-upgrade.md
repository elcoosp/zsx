# Zig version upgrade playbook (WP 11.7)

ZSX supports `current` and `current-1` Zig (ADR-0002). To move the floor:

1. Bump `minimum_zig_version` in `build.zig.zon`.
2. Run the full gate on the new Zig: `zig build test`, `golden`,
   `conformance`, `visual`, `bench-smoke`, real dvui/nanoui builds.
3. Fix API drift in one place: `src/compat.zig` holds version shims;
   prefer fixing call sites over growing the shim file.
4. Update the CI matrix pin (`mlugg/setup-zig` version) and this doc.
5. Changelog entry noting the new minimum; `zsx doctor` already probes
   the installed version against the package minimum.
