# Sources and licenses

Project code is licensed under Apache-2.0. The license text comes from the
[Apache Software Foundation](https://www.apache.org/licenses/LICENSE-2.0.txt).

| Source | Use | License |
| --- | --- | --- |
| [cmder 0.6.1](https://github.com/hustcer/cmder/tree/v0.6.1) | Runtime dependency. The adapter calls its public parser and typed context accessors. | MIT |
| [cmder v0.6.1 CLI example](https://github.com/hustcer/cmder/blob/v0.6.1/src/examples/cli/main.mbt) | The example's published `db migrate up` and `down` commands, `--dry-run`, `--steps`, `-s` and default rollback count supply the baseline vocabulary. The case suite and candidate modifications are written for argv-drift. | MIT |
| [MoonBit core](https://github.com/moonbitlang/core) | JSON, strings, environment and CLI I/O from the installed toolchain. | Apache-2.0 |
| [moonbitlang/x 0.5.7](https://mooncakes.io/docs/moonbitlang/x@0.5.7) | Runtime dependency. The evidence code calls its SHA-256 and hex encoding functions. | Apache-2.0 |
| [moonbitlang/async 0.22.10](https://mooncakes.io/docs/moonbitlang/async@0.22.10) | Subprocess and file handling for the verification scripts and the release gate runner. | Apache-2.0 |
| [actions/checkout](https://github.com/actions/checkout), [actions/upload-artifact](https://github.com/actions/upload-artifact), [actions/download-artifact](https://github.com/actions/download-artifact) | GitHub Actions dependencies for separate source checkouts and evidence transfer. | MIT |
| [setup-moonbit v1.27](https://github.com/hustcer/setup-moonbit/tree/v1.27) | Installs the MoonBit toolchain in GitHub Actions. | MIT |
| [BatchContour distribution verifier](https://github.com/cosettese/batchcontour/blob/8633ebe6b08b7f613e6ea153a38ebba0ff702e15/scripts/verify-distribution.mbtx) | The archive check adapts its temporary workspace, path checks, and platform-specific archive commands. | Apache-2.0 |

The reducer draws on the deletion principle in Zeller and Hildebrandt,
[Simplifying and Isolating Failure-Inducing Input](https://www.st.cs.uni-saarland.de/papers/tse2002/)
(IEEE Transactions on Software Engineering, 2002). Conceptual reference only.
No paper text, source code or fixtures are redistributed. The sliding-window
search and CLI evidence checks are implemented here.

The optional process verifier builds BatchContour at
[37f65c1](https://github.com/cosettese/batchcontour/tree/37f65c13b650d2723b943a0931195ea18d7a47cd)
and [8633ebe](https://github.com/cosettese/batchcontour/tree/8633ebe6b08b7f613e6ea153a38ebba0ff702e15).
The latter supplies the pull-request and Actions fixtures under
[examples](https://github.com/cosettese/batchcontour/tree/8633ebe6b08b7f613e6ea153a38ebba0ff702e15/examples).
These Apache-2.0 inputs are read from the temporary clone at runtime.

The regression tests use project-authored inputs. The compatibility algorithm
and evidence schema are implemented in this repository.
