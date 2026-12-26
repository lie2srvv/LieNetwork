# Concord security backport

LieNetwork pins Concord at `1a5fa60285bc2a864a5cd539c55a81f13b31eba0`
for its existing native ABI. `concord-quickjs-0.15.patch` backports the five
applicable runtime/notice/lockfile changes from
[concord-net/concord@681f54b](https://github.com/concord-net/concord/commit/681f54bb28278a28875bfd8bf2304e551f71a5ec).
It updates the MITM script engine without importing unrelated network changes.

The Android Gradle task and desktop Flutter native hook apply and validate the
same patch before Cargo runs. Normal Flutter builds need no extra command.
Initialization requires the already pinned Git submodules; a source archive without
the submodule Git metadata is not a release checkout. To run Concord tests directly
on this pin, from the LieNetwork root run:

    dart plugins/setup/setup_hooks/bin/prepare_concord.dart . concord

This intentionally leaves five reviewed changes in the Concord worktree. Repeating
the command leaves them unchanged. If it reports conflicting files, keep your
edits and build in a separate clean checkout; the preparer does not reset them.
The existing, checksum-verified curl CA bundle from release CI is allowed.
