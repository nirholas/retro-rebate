# RetroRebate

RetroRebate is a Uniswap v4 hook (Solidity, Foundry) that pays traders a volume rebate out of the pool's own flow: it skims a slice of every swap into the current epoch's pot, and once the epoch has closed each trader claims `pot x their volume / total volume` on-chain, with no Merkle root and no off-chain computation. **Unaudited.**

- **Site:** https://retro-rebate.pages.dev
- **Catalogue:** https://hookforge.pages.dev
- **Contract:** [`src/hooks/RetroRebateHook.sol`](src/hooks/RetroRebateHook.sol)
- **Licence:** Apache-2.0

## What it does

| | |
|---|---|
| Callbacks | `afterInitialize`, `afterSwap`, `afterSwapReturnsDelta` (address mask `0x1044`) |
| Pool fee | Static. The pool's own LP fee is not changed. |
| Skim | `skimBps`, in hundredths of a bip, taken from the unspecified currency of each swap. Ceiling 100000 (10%). |
| Where the skim sits | In the hook, as ERC-6909 claims on the `PoolManager`, booked to the pot (`pot0`, `pot1`) of the epoch it landed in. The hook holds the pots until traders claim. |
| Epochs | `epochLength` seconds, aligned to absolute time: epoch = `timestamp / epochLength`. |
| Pools served | One. The first pool initialized with the hook is bound; any other reverts `WrongPool`. |
| Admin | No owner, no pause switch, no upgrade path. `skimBps` and `epochLength` are constructor arguments and cannot change. |

## How it works

Volume rebates are how every venue rewards its best flow, and on-chain they are almost always a lie about where the computation happens. A team totals volume off-chain, posts a Merkle root, and traders claim against it. The rebate is real; the decentralisation is not.

Whoever runs the script chooses who is in the tree, can publish late, can publish never, and is the only party who can tell you whether the number is right. The reason it is done that way is that per-trader accounting looks expensive, and in a continuous scheme it is: paying a share of a pot that is still growing means either an accumulator per trader or an unbounded loop. Epochs make it cheap.

The hook skims `skimBps` of every swap into that epoch's pot and records the volume each account traded in it, which is two storage writes. Once an epoch has closed, both numbers are final, so a claim is one multiplication and a transfer: payout = pot(epoch) * volume(epoch, account) / totalVolume(epoch) There is nothing to publish, nothing to compute off-chain, and nothing anybody can withhold. A trader who never claims simply leaves their share, and because a closed epoch's pot is fixed, that costs nobody else anything.

Volume is attributed to whatever address the swap names in `hookData`, and this deliberately needs no signature. Naming somebody else credits them with volume you paid for, so the only thing a forged attribution achieves is giving away your own rebate. A swap that names nobody credits the router it came through, which lets a router run the rebate for its users and split it however it likes.

## Prior art

Volume rebates, referral fees and loyalty discounts all exist as hooks, and all of them either discount at the point of trade (which cannot depend on a total that is not known yet) or settle against an off-chain Merkle root. Doing the accounting on-chain in closed epochs, so the rebate is a division anybody can verify and nobody can withhold, is the contribution here.

## Where it does not help

The rebate arrives after the epoch ends, so it is worth less than the same value taken off the trade, and a trader who wants a discount now is better served by a hook that discounts now. Epoch length is a real tradeoff rather than a parameter to shrug at: short epochs pay out sooner and let a single large trade dominate a small pot, long ones smooth that out and make the rebate feel remote.

## Using it

`skimBps` and `epochLength` are constructor arguments, so they are fixed per deployment. `skimBps` is in hundredths of a bip (`5000` is 0.5%; the ceiling `100000` is 10%, above which the constructor reverts `SkimTooLarge`). `epochLength` is in seconds and must not be zero (`InvalidEpoch`).

```solidity
// Deployed at a CREATE2 address whose low bits are 0x1044 (script/Deploy.s.sol mines the salt).
RetroRebateHook hook = new RetroRebateHook{salt: salt}(poolManager, 5_000, 1 days);

PoolKey memory key = PoolKey(currency0, currency1, 3000, 60, IHooks(address(hook)));
poolManager.initialize(key, startingSqrtPriceX96);   // binds this pool to the hook
```

Volume is credited to the address a swap names in `hookData`: pass `abi.encode(trader)` to credit `trader`. With empty `hookData` the volume is credited to the `sender` the hook sees, which is the router that called the `PoolManager`. No signature is needed: naming somebody else only gives away your own rebate.

```solidity
// swap with hookData = abi.encode(trader): volume goes to `trader`

uint256 epoch = hook.currentEpoch() - 1;               // a closed epoch
(uint256 owed0, uint256 owed1) = hook.claimable(epoch, trader);
hook.claim(epoch, recipient);                          // called by `trader`; pays both currencies as real tokens
```

`claim` reverts `EpochNotClosed` for the running epoch, `AlreadyClaimed` the second time, and `NothingToClaim` if the caller traded nothing in that epoch.

### Parameters

| Constructor argument | Meaning | Limits |
|---|---|---|
| `skimBps` | Share of each swap sent to the epoch pot, in hundredths of a bip | At most `100000` (10%), else `SkimTooLarge` |
| `epochLength` | Epoch length in seconds | Greater than zero, else `InvalidEpoch` |

## What it reverts with

| Error | Meaning |
| --- | --- |
| `AlreadyClaimed(uint256)` | This account has already taken its share of that epoch. |
| `EpochNotClosed(uint256)` | The epoch is still running, so its pot and its total are not final. |
| `HookFeeTooLarge()` | Fee is higher than the maximum allowed fee. |
| `InvalidEpoch()` | An epoch length of zero would make every swap its own epoch and every pot a rounding error. |
| `NothingToClaim(uint256)` | The account traded nothing in that epoch. |
| `PayoutNotPoolManager()` | Only the `PoolManager` may drive the callback. Named distinctly because `BaseHook` declares its own. |
| `SkimTooLarge()` | The skim must leave the swap worth doing. |
| `WrongPool()` | This hook serves one pool, bound at its first initialization. |

## The callbacks it claims

Uniswap v4 reads a hook's permissions from the low fourteen bits of its own address, which is why deploying one means mining a CREATE2 salt. This hook claims 3 of the fourteen:

- `afterInitialize`
- `afterSwap`
- `afterSwapReturnsDelta`

Mask: `0x1044`, so every deployment of this hook has an address ending in those bits.

## It says what it is, on-chain

Every hook in this family implements `IHookMetadata`: four view functions that let an indexer, a wallet, a router or an agent identify a hook from its address alone, with no registry in the loop.

```bash
cast call $HOOK "hookName()(string)"    # RetroRebate
cast call $HOOK "hookVersion()(string)" # 1.0.0
cast call $HOOK "specURI()(string)"     # the machine-readable manifest
cast call $HOOK "hookTags()(string[])"  # rebate, volume, epochs, no-merkle, no-admin
```

The manifest this repository ships as [`hook.json`](hook.json) is what `specURI()` points at.

## Build and test

```bash
git clone --recurse-submodules https://github.com/nirholas/retro-rebate
cd retro-rebate
forge build
forge test
```

Solidity 0.8.26, EVM version `cancun` (Uniswap v4 requires transient storage). Tested with Foundry 1.10.1.

## Deploy

```bash
# Dry run: mines the salt and prints the address without sending anything.
forge script script/Deploy.s.sol --rpc-url $RPC_URL

# For real.
forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify
```

Needs `PRIVATE_KEY`, `SKIM_BPS` and `EPOCH_LENGTH` in the environment (both are constructor arguments and cannot change afterwards; see `.env.example`) and a funded deployer on the target chain. See [`docs/deploying.md`](docs/deploying.md).

## Status

**Unaudited.** Built on OpenZeppelin's `uniswap-hooks` base contracts and tested against a real `PoolManager` with 12 hook tests and 4 deploy-script tests. No third party has reviewed it. Read "where it does not help" above before putting money behind it.

Not affiliated with Uniswap Labs.

## FAQ

### What does RetroRebate do?

It rebates trading volume without a Merkle tree. Each swap sends `skimBps` of its unspecified currency into the pot of the epoch it happens in and records the swap's volume against an account. When the epoch is over both numbers are final, so a claim is one multiplication: `pot(epoch) x volume(epoch, account) / totalVolume(epoch)`.

### Why no Merkle root?

Nothing needs to be computed off-chain. Whoever posts a Merkle root chooses who is in the tree and can publish late or never. Here the totals are on-chain and fixed once an epoch closes, so nobody can withhold or change a rebate.

### When can a trader claim?

Only after the epoch has ended. `claimable` returns zero for the running epoch and `claim` reverts `EpochNotClosed`. The rebate therefore arrives later than a discount taken at the point of trade, which is the limitation the README states under "Where it does not help".

### How is volume measured?

By the skim taken from each swap's unspecified currency, summed across both currencies. It is consistent within one currency but not across the pair, so volume is not normalised by price.

### Who gets the credit for a swap?

The address encoded in the swap's `hookData` if it is a 32-byte ABI-encoded address, otherwise the `sender` the hook sees (normally the router). No signature is required.

### Does the hook hold funds?

Yes. The skim is held by the hook as ERC-6909 claims on the `PoolManager`, booked to its epoch's pot, until traders claim. There is no owner and no sweep function, so a share that is never claimed stays in the hook.

### Can one deployment serve several pools?

No. It binds the first pool initialized with it, and every other pool reverts `WrongPool`.

### Is it audited?

No. Nobody outside this repository has reviewed it. Read the contract, "Where it does not help" above, and `test/RetroRebateHook.t.sol` first.

### How do I deploy it and run the tests?

`forge test` runs the suite (16 tests passed with Foundry 1.10.1 on 2026-12-10). To deploy, set `PRIVATE_KEY`, `SKIM_BPS` and `EPOCH_LENGTH` and run `forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast`. The script mines the CREATE2 salt for the `0x1044` address bits.

<!-- three.ws:growth -->
## More from the same author

- [All repositories by nirholas](https://github.com/nirholas/nirholas#readme): the full catalog, grouped by topic
- [three.ws](https://three.ws): the platform for 3D AI agents with Solana wallets, a skill marketplace and x402 payments
- Questions or ideas: [open an issue](https://github.com/nirholas/retro-rebate/issues) or [start a discussion](https://github.com/nirholas/retro-rebate/discussions)

<!-- /three.ws:growth -->

<!-- nirholas:watermark -->

---

<p align="center">
  Built by <a href="https://github.com/nirholas"><b>nirholas</b></a> · <a href="https://x.com/nichxbt">@nichxbt</a> · <a href="https://github.com/nirholas">github.com/nirholas</a>
</p>

<!-- /nirholas:watermark -->
