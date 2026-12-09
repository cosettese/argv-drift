# Sources and licenses

Project code is licensed under Apache-2.0. The license text comes from the
[Apache Software Foundation](https://www.apache.org/licenses/LICENSE-2.0.txt).

| Source | Use | License |
| --- | --- | --- |
| [cmder 0.6.1](https://github.com/hustcer/cmder/tree/v0.6.1) | Runtime dependency. The adapter calls its public parser and typed context accessors. | MIT |
| [cmder v0.6.1 CLI example](https://github.com/hustcer/cmder/blob/v0.6.1/src/examples/cli/main.mbt) | The example's published `db migrate up` and `down` commands, `--dry-run`, `--steps`, `-s` and default rollback count supply the baseline vocabulary. The case suite and candidate modifications are written for argv-drift. | MIT |
| [MoonBit core](https://github.com/moonbitlang/core) | JSON, strings, environment and CLI I/O from the installed toolchain. | Apache-2.0 |
| [moonbitlang/async 0.22.10](https://mooncakes.io/docs/moonbitlang/async@0.22.10) | Development-only subprocess and temporary-file handling for the end-to-end script. | Apache-2.0 |
| [BatchContour distribution verifier](https://github.com/cosettese/batchcontour/blob/8633ebe6b08b7f613e6ea153a38ebba0ff702e15/scripts/verify-distribution.mbtx) | The archive check adapts its temporary workspace, path checks, and platform-specific archive commands. | Apache-2.0 |

The regression tests use project-authored inputs. The compatibility algorithm
and evidence schema are implemented in this repository.
