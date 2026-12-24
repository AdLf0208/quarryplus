# Working on this Horizon native mod

> **Build/test is hosted only:** use `ports/tools/gh-slice.sh` (`test/github-actions-<mod>`);
> the workflow runs fmt/clippy/test, package x2 + check/fits + e2e and uploads `hmod-package-<runid>`;
> `mirror` deploys the `.hmod`. Do not run local cargo/build/test/e2e; see `../_shared/github-actions-pipeline.md`.

This is a **flat SDK package** (mod API 0.2): `horizon-mod.toml` + `Cargo.toml` +
`src/lib.rs` (`impl mod_api::Hooks`) + `src/runtime.rs` (the pure rules and their tests) +
`assets/` + `data/`. Horizon retired the `.hnmod` container in the mod-API merge (#16941),
so there is no `compatibility.json`, `mixins/<id>/`, `horizon-mixin.toml`, plan/injection
schema or `rust-toolchain.toml` here, and none of them should be recreated.

- Only the API the SDK publishes: `cargo horizon-mod hooks <text>` finds the exact method;
  never guess a name, and record an API gap in `notes.md` instead of faking one.

- The delivered package is `quarryplus.hmod` **in the port root**, never in `target/`;
  `LICENSE` and `LICENSE-NOTICE.md` travel inside it.

- Keep the port separate from Horizon and horizon-mixins; never modify the pin checkouts,
  never commit binaries, exported sources or Minecraft assets, and never put Mojang files
  in the tree.

- `python3 ports/tools/check-skills.py --notes ports/quarryplus` must stay green, and
  `notes.md` records every claim with its command and output.
