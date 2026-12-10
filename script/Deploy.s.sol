// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {IPoolManager} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {Hooks} from "@uniswap/v4-core/src/libraries/Hooks.sol";
import {HookMiner} from "@uniswap/v4-periphery/test/shared/HookMiner.sol";

import {Chains} from "src/libraries/Chains.sol";
import {IHookMetadata} from "src/interfaces/IHookMetadata.sol";
import {RetroRebateHook} from "src/hooks/RetroRebateHook.sol";

/**
 * @title DeployRetroRebate
 * @notice Deploys RetroRebate deterministically to any chain with a Uniswap v4 `PoolManager`.
 *
 * @dev A v4 hook only works at an address whose low fourteen bits spell out the callbacks it implements, so the
 * deployment starts by mining a CREATE2 salt. Mining against `Chains.CREATE2_DEPLOYER` makes the result
 * reproducible: anyone can re-run this script and derive the same address without trusting a published one.
 *
 * The address is not the same on every chain, because the hook takes its `PoolManager` as a constructor argument
 * and that changes the init code. What is guaranteed is that the address is a pure function of (source, compiler
 * settings, chain).
 *
 * Usage:
 *
 *   forge script script/Deploy.s.sol --rpc-url $RPC_URL                       # dry run, sends nothing
 *   forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify  # for real
 *
 * Salt mining is a view loop that never reaches the chain, but it does consume script gas; some chains need
 * `--gas-limit 30000000000` or it fails with `EvmError: OutOfGas` inside the miner.
 *
 * Requires `SKIM_BPS` and `EPOCH_LENGTH` in the environment: the rebate skim (hundredths of a bip) and the epoch
 * length (seconds) are constructor arguments that cannot change afterwards. For example, the values the tests use:
 *
 *   SKIM_BPS=5000 EPOCH_LENGTH=86400
 *
 * Also requires `PRIVATE_KEY` in the environment (or `--account` / `--ledger`). Re-running is safe: a hook already
 * deployed at its mined address is reported and skipped rather than redeployed.
 */
contract DeployRetroRebate is Script {
    uint160 internal constant FLAGS = uint160(Hooks.AFTER_INITIALIZE_FLAG | Hooks.AFTER_SWAP_FLAG | Hooks.AFTER_SWAP_RETURNS_DELTA_FLAG);

    /// @dev `SKIM_BPS` does not fit the hook's `uint24`.
    error SkimValueTooLarge(uint256 value);

    /// @dev `EPOCH_LENGTH` does not fit the hook's `uint32`.
    error EpochValueTooLarge(uint256 value);

    /// @notice Reads the skim from `SKIM_BPS`, in hundredths of a bip (`100000` is 10%, the hook's ceiling).
    /// @dev The skim is part of what the pool is and cannot change after deployment, so it is supplied by whoever
    /// deploys rather than baked into the script.
    function skimFromEnv() public view returns (uint24) {
        return checkedSkim(vm.envUint("SKIM_BPS"));
    }

    /// @notice Narrows a skim to the hook's `uint24`, refusing a value that would silently truncate.
    function checkedSkim(uint256 value) public pure returns (uint24) {
        if (value > type(uint24).max) revert SkimValueTooLarge(value);
        return uint24(value);
    }

    /// @notice Reads the epoch length in seconds from `EPOCH_LENGTH`. The hook's constructor rejects zero.
    function epochLengthFromEnv() public view returns (uint32) {
        return checkedEpochLength(vm.envUint("EPOCH_LENGTH"));
    }

    /// @notice Narrows an epoch length to the hook's `uint32`, refusing a value that would silently truncate.
    function checkedEpochLength(uint256 value) public pure returns (uint32) {
        if (value > type(uint32).max) revert EpochValueTooLarge(value);
        return uint32(value);
    }

    function run() external {
        IPoolManager manager = Chains.poolManager(block.chainid);
        require(address(manager) != address(0), "no Uniswap v4 PoolManager known for this chain");

        uint24 skimBps = skimFromEnv();
        uint32 epochLength = epochLengthFromEnv();

        bytes memory creationCode = type(RetroRebateHook).creationCode;
        bytes memory constructorArgs = abi.encode(manager, skimBps, epochLength);

        (address predicted, bytes32 salt) =
            HookMiner.find(Chains.CREATE2_DEPLOYER, FLAGS, creationCode, constructorArgs);

        console2.log("chain          ", block.chainid);
        console2.log("PoolManager    ", address(manager));
        console2.log("RetroRebate ", predicted);

        if (predicted.code.length > 0) {
            console2.log("already deployed; nothing to do");
            return;
        }

        vm.startBroadcast();
        RetroRebateHook hook = new RetroRebateHook{salt: salt}(manager, skimBps, epochLength);
        vm.stopBroadcast();

        require(address(hook) == predicted, "mined address did not match the deployment");
        // A hook that cannot say what it is defeats the point of the catalogue, so prove it answers before finishing.
        require(
            keccak256(bytes(IHookMetadata(address(hook)).hookName())) == keccak256(bytes("RetroRebate")),
            "deployed hook does not identify itself"
        );

        console2.log("deployed and verified self-description");
    }
}
