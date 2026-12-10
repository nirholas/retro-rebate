# AGENTS.md

Operating notes for AI coding agents (Claude Code, Codex, Cursor, Copilot and others) working in this repository. Everything here is derived from the files actually in the tree, so trust it over guesses, and update it when the facts change.

## What this repository is

A Uniswap v4 hook (Solidity, Foundry) that skims each swap into a per-epoch pot and pays it back to traders pro rata by volume once the epoch closes, with no Merkle root. Unaudited.

- Homepage: https://retro-rebate.pages.dev
- Source: https://github.com/nirholas/retro-rebate
- Primary language: Solidity
- License: Apache License 2.0 (see the LICENSE file)

## Repository layout

- `src/hooks/RetroRebateHook.sol`: the hook. `src/base/`: `ForgeMetadata` (IHookMetadata) and `ForgePayout` (pays claims as real tokens).
- `test/`: `RetroRebateHook.t.sol` (12 tests), `DeployScript.t.sol` (4 tests), `utils/ForgeTest.sol`.
- `script/Deploy.s.sol`: mines the CREATE2 salt and deploys. Reads `SKIM_BPS`, `EPOCH_LENGTH` and `PRIVATE_KEY` from the environment (see `.env.example`).
- `web/`: the site source. `node web/build.mjs` writes `web/dist`.
- `docs/`: deploying and integrating notes. `hook.json`: the manifest `specURI()` points at.
- `lib/`: git submodules. Clone with `--recurse-submodules`.

## Setup

```bash
git clone --recurse-submodules https://github.com/nirholas/retro-rebate
cd retro-rebate
```

No npm install is needed. Foundry is required for the contracts; Node is only used for `node web/build.mjs`.

## Commands

| Task | Command |
|---|---|
| build contracts | `forge build` |
| test (16 tests) | `forge test` |
| build the site | `node web/build.mjs` |

Run `forge test` before you consider a change finished. If a command fails on code you did not touch, say so in your report instead of skipping it.

## Hook rules

- The hook's callbacks are fixed by the low 14 bits of its address (mask `0x1044`). Changing `getHookPermissions()` changes the salt that must be mined.
- `skimBps` and `epochLength` are constructor arguments. The hook serves one pool (`WrongPool` otherwise).
- It is unaudited. The hook holds each epoch's pot as ERC-6909 claims until traders claim, so do not describe it as holding no funds.

## Conventions

- `.env` files are gitignored; never commit credentials, and read configuration from environment variables.
- Read the surrounding code before adding to it, and match its naming, file organisation and error-handling style.
- Keep `README.md` accurate: if a change alters behaviour, commands or configuration, update the docs in the same commit.
- Do not leave TODO comments, stub functions, placeholder data or commented-out code behind. Finish what you start or leave it out.
- Small, focused commits with a subject line that describes the change, not the act of committing.

## Where to raise things

- Bugs and feature requests: https://github.com/nirholas/retro-rebate/issues
- Questions and ideas: https://github.com/nirholas/retro-rebate/discussions
- Security issues: report privately at https://github.com/nirholas/retro-rebate/security/advisories/new, never in a public issue.
